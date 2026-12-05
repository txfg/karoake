// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CoreAudio

/// One take's ears: the microphone, and the queue everything heard is worked
/// through on. Each buffer is turned into a pitch as it arrives and let go.
/// No sound is kept, written or sent, only the take's list of notes.
final class NotchKaraokeRecorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// The voice's level from 0 to 1 and whether it is holding a note, a few
    /// times a second, on the main queue.
    var onLevel: ((Double, Bool) -> Void)?
    /// The microphone stopped by itself, said on the main queue.
    var onUnavailable: (() -> Void)?

    private let queue = DispatchQueue(label: "com.vorssaint.notch-karaoke", qos: .userInitiated)
    private let session = AVCaptureSession()
    private let listener = NotchKaraokeListener(microphoneRate: 48_000)
    private var clock: NotchKaraokeClock
    private var observers: [NSObjectProtocol] = []
    private var samples: [Float] = []
    private var voice: [Float] = []
    private var meteredAt = 0.0
    private var stopped = false

    init(clock: NotchKaraokeClock) {
        self.clock = clock
        super.init()
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    /// Opens the microphone off the main queue, which a device waking up
    /// would otherwise hold, and answers on it.
    func start(completion: @escaping (Bool) -> Void) {
        queue.async { [self] in
            var running = false
            if !stopped, configure() {
                for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
                    observers.append(NotificationCenter.default.addObserver(
                        forName: name, object: session, queue: .main) { [weak self] _ in self?.onUnavailable?() })
                }
                session.startRunning()
                running = session.isRunning
            }
            if !running { close() }
            let started = running
            DispatchQueue.main.async { completion(started) }
        }
    }

    /// Where the song is now, as its player just said.
    func follow(_ clock: NotchKaraokeClock) {
        queue.async { self.clock = clock }
    }

    /// The song's latest sound, from the queue that reads it. The samples are
    /// only good for the length of the call, so it waits its turn here.
    func hearSong(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) {
        let time = ProcessInfo.processInfo.systemUptime
        queue.sync {
            guard !stopped, clock.playing else { return }
            listener.hearSong(samples, sampleRate: sampleRate, at: time)
        }
    }

    /// Stops listening and lets the take go.
    func stop() {
        queue.async { [self] in close() }
    }

    /// Stops listening and says, on the main queue, how the take went.
    func finish(lines: [NotchKaraokeLine], completion: @escaping (NotchKaraokeReport) -> Void) {
        queue.async { [self] in
            close()
            let report = NotchKaraokeScoring.report(take: listener.take, lines: lines)
            DispatchQueue.main.async { completion(report) }
        }
    }

    private func close() {
        stopped = true
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        if session.isRunning { session.stopRunning() }
    }

    private func configure() -> Bool {
        guard let device = Self.microphone(), let input = try? AVCaptureDeviceInput(device: device) else { return false }
        let output = AVCaptureAudioDataOutput()
        // One representation whatever the microphone speaks, at its own rate
        // and channel count, as the recorder asks for it.
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
        return true
    }

    /// The microphone macOS would pick, unless that is a wireless headset's.
    /// Asking a headset for its microphone drops what it plays to the sound
    /// of a phone call, which would spoil the very song being sung, so a
    /// wired or built-in microphone is taken in its place where there is one.
    private static func microphone() -> AVCaptureDevice? {
        guard let chosen = AVCaptureDevice.default(for: .audio), isWireless(chosen) else {
            return AVCaptureDevice.default(for: .audio)
        }
        let others = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio,
                                                      position: .unspecified).devices
        return others.first { !isWireless($0) } ?? chosen
    }

    private static func isWireless(_ device: AVCaptureDevice) -> Bool {
        let transport = UInt32(bitPattern: device.transportType)
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let time = ProcessInfo.processInfo.systemUptime
        guard !stopped, CMSampleBufferIsValid(sampleBuffer),
              let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              description.mFormatID == kAudioFormatLinearPCM,
              description.mFormatFlags & kAudioFormatFlagIsFloat != 0, description.mBitsPerChannel == 32,
              let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        // Channels kept apart come one whole channel after another, and the
        // first is voice enough. Interleaved ones are averaged.
        let apart = description.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let channels = apart ? 1 : max(1, Int(description.mChannelsPerFrame))
        let count = frames * channels
        let bytes = count * MemoryLayout<Float>.size
        guard frames > 0, CMBlockBufferGetDataLength(block) >= bytes else { return }
        if samples.count < count { samples = [Float](repeating: 0, count: count) }
        if voice.count < frames { voice = [Float](repeating: 0, count: frames) }
        let copied = samples.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: base) == kCMBlockBufferNoErr
        }
        guard copied else { return }
        let scale = 1 / Float(channels)
        for frame in 0..<frames {
            var sum: Float = 0
            for channel in 0..<channels { sum += samples[frame * channels + channel] }
            voice[frame] = sum * scale
        }
        let heard = voice.withUnsafeBufferPointer {
            listener.hearVoice(UnsafeBufferPointer(rebasing: $0[..<frames]), sampleRate: description.mSampleRate,
                               at: time, position: clock.position(at:))
        }
        guard let heard, time - meteredAt >= 0.1 else { return }
        meteredAt = time
        let level = min(1, max(0, Double(heard.level + 60) / 50))
        let voiced = heard.note > 0 && Double(heard.clarity) >= NotchKaraokeSignal.voicedClarity
        DispatchQueue.main.async { [weak self] in self?.onLevel?(level, voiced) }
    }
}
