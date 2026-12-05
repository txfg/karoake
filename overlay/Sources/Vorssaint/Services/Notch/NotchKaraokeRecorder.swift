// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CoreAudio

/// One take's ears: the microphone, and the queue everything heard is worked
/// through on. Each buffer is turned into a pitch as it arrives and let go.
/// No sound is kept, written or sent, only the take's list of notes.
final class NotchKaraokeRecorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// The picture of the take's last few seconds, up to fifteen times a
    /// second while a page is watching, on the main queue.
    var onShown: ((NotchKaraokeTrace) -> Void)?
    /// The take's count, each time a stretch of singing has been judged:
    /// twice a second at the most, page or no page, on the main queue.
    var onCounted: ((NotchKaraokeTally) -> Void)?
    /// The microphone stopped by itself, or the take is as long as one may
    /// be. Said on the main queue.
    var onEnded: (() -> Void)?

    private let queue = DispatchQueue(label: "com.vorssaint.notch-karaoke", qos: .userInitiated)
    private let session = AVCaptureSession()
    private let listener = NotchKaraokeListener(microphoneRate: 48_000)
    private var clock: NotchKaraokeClock
    /// Nobody asked for this take, so it wakes no headset for it.
    private let unasked: Bool
    private var observers: [NSObjectProtocol] = []
    private var samples: [Float] = []
    private var voice: [Float] = []
    private var energies: [Float] = []
    /// Which of the microphone's channels the voice is on.
    private var channel = 0
    private var metered = false
    /// The take's picture and count, kept whether or not anything watches:
    /// the points are the take's, not the page's.
    private var play = NotchKaraokePlay()
    private var playedAt = 0.0
    /// How far into the take they have been brought.
    private var played = NotchKaraokeGlimpse.Mark()
    private var counted = 0
    private var full = false
    private var stopped = false

    init(clock: NotchKaraokeClock, unasked: Bool = false) {
        self.clock = clock
        self.unasked = unasked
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
                        forName: name, object: session, queue: .main) { [weak self] _ in self?.onEnded?() })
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

    /// Whether anything is watching the take.
    func meter(_ watched: Bool) {
        queue.async { self.metered = watched }
    }

    /// Stops listening and lets the take go.
    func stop() {
        queue.async { [self] in close() }
    }

    /// Stops listening and says, on the main queue, how the take went and
    /// what it counted along the way.
    func finish(lines: [NotchKaraokeLine], completion: @escaping (NotchKaraokeReport, NotchKaraokeTally) -> Void) {
        queue.async { [self] in
            // The score first: a microphone can take its time closing.
            stopped = true
            let report = NotchKaraokeScoring.report(take: listener.take, lines: lines)
            let tally = play.end()
            DispatchQueue.main.async { completion(report, tally) }
            close()
        }
    }

    private func close() {
        stopped = true
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        if session.isRunning { session.stopRunning() }
    }

    private func configure() -> Bool {
        guard let device = Self.microphone(sparing: unasked), let input = try? AVCaptureDeviceInput(device: device) else { return false }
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
    /// of a phone call, which would spoil the very song being sung, so the
    /// Mac's own microphone is taken in its place, or else one on a cable.
    /// Nothing else is: not a phone lending its microphone, and not a device
    /// that is only software. A take that began by itself goes without
    /// sooner than take the headset's: nobody chose to hear a song that way.
    private static func microphone(sparing: Bool) -> AVCaptureDevice? {
        guard let chosen = AVCaptureDevice.default(for: .audio) else { return nil }
        guard [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport(of: chosen)) else {
            return chosen
        }
        let others = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio,
                                                      position: .unspecified).devices
        for wanted in [kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeUSB] {
            if let device = others.first(where: { transport(of: $0) == wanted }) { return device }
        }
        return sparing ? nil : chosen
    }

    private static func transport(of device: AVCaptureDevice) -> UInt32 {
        UInt32(truncatingIfNeeded: device.transportType)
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
        // first is voice enough.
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
        // Of several channels the voice is on the one with the most in it:
        // an interface's other inputs are silent, and averaging them in would
        // only quieten the singer. It stays with the one it has until another
        // is plainly louder, so that two alike never trade places mid-note.
        if channels > 1 {
            if energies.count != channels { energies = [Float](repeating: 0, count: channels) }
            for index in 0..<channels { energies[index] = 0 }
            for frame in 0..<frames {
                for index in 0..<channels {
                    let sample = samples[frame * channels + index]
                    energies[index] += sample * sample
                }
            }
            if channel >= channels { channel = 0 }
            if let loudest = energies.indices.max(by: { energies[$0] < energies[$1] }),
               energies[loudest] > 2 * energies[channel] {
                channel = loudest
            }
        } else {
            channel = 0
        }
        for frame in 0..<frames { voice[frame] = samples[frame * channels + channel] }
        let heard = voice.withUnsafeBufferPointer {
            listener.hearVoice(UnsafeBufferPointer(rebasing: $0[..<frames]), sampleRate: description.mSampleRate,
                               at: time, position: clock.position(at:))
        }
        if listener.isFull, !full {
            full = true
            DispatchQueue.main.async { [weak self] in self?.onEnded?() }
        }
        guard heard != nil, time - playedAt >= NotchKaraokeTrace.reading else { return }
        playedAt = time
        play.hear(listener.glimpse(past: &played))
        let tally = play.tally
        if tally.judged != counted {
            counted = tally.judged
            DispatchQueue.main.async { [weak self] in self?.onCounted?(tally) }
        }
        guard metered else { return }
        let trace = play.trace
        DispatchQueue.main.async { [weak self] in self?.onShown?(trace) }
    }
}
