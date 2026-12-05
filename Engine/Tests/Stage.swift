// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
@testable import KaraokeEngine

/// A song and a singer made of arithmetic, so a test knows exactly what was
/// sung and what the score ought to say about it.
enum Stage {
    static let rate = 48_000.0
    static let lineLength = 4.0
    static let noteLength = 0.4
    static let notesPerLine = 8
    static let lineCount = 10
    static var duration: Double { Double(lineCount) * lineLength + 1 }

    /// A small generator with a fixed seed: the same song on every run.
    struct Dice {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state >> 33
        }
        mutating func unit() -> Double { Double(next() % 1_000_000) / 1_000_000 }
    }

    /// The tune: a walk up and down the scale of C, a line at a time.
    static let melody: [[Int]] = {
        let scale = [60, 62, 64, 65, 67, 69, 71, 72, 74, 76]
        var dice = Dice(state: 7)
        var step = 2
        return (0..<lineCount).map { _ in
            (0..<notesPerLine).map { _ in
                step = min(scale.count - 1, max(0, step + Int(dice.next() % 5) - 2))
                return scale[step]
            }
        }
    }()

    static let chords: [[Int]] = [[48, 60, 64, 67], [41, 57, 60, 65], [43, 59, 62, 67], [45, 57, 60, 64]]

    static var lines: [NotchKaraokeLine] {
        (0..<lineCount).map {
            NotchKaraokeLine(start: Double($0) * lineLength, end: Double($0) * lineLength + Double(notesPerLine) * noteLength,
                             text: "Line number \($0 + 1) of the song")
        }
    }

    /// The tune's note at a moment, as a MIDI number, or nil between lines.
    static func note(at time: Double) -> Double? {
        guard time >= 0 else { return nil }
        let line = Int(time / lineLength)
        guard line < lineCount else { return nil }
        let index = Int((time - Double(line) * lineLength) / noteLength)
        return index < notesPerLine ? Double(melody[line][index]) : nil
    }

    static func hertz(_ note: Double) -> Double { 440 * pow(2, (note - 69) / 12) }

    /// A steady note and its overtones, each at its own strength.
    static func tone(_ frequency: Double, rate: Double, count: Int, overtones: [Double] = [0.3, 0.2, 0.1]) -> [Float] {
        (0..<count).map { index in
            let phase = 2 * Double.pi * frequency * Double(index) / rate
            var sample = 0.0
            for (overtone, weight) in overtones.enumerated() { sample += weight * sin(phase * Double(overtone + 1)) }
            return Float(sample)
        }
    }

    /// A voice following `note`, with the overtones of a sung vowel.
    static func voice(duration: Double = Stage.duration, level: Float = 0.2, vibrato: Double = 0,
                      note: (Double) -> Double?) -> [Float] {
        let count = Int(duration * rate)
        var samples = [Float](repeating: 0, count: count)
        var phase = 0.0
        var gain: Float = 0
        let overtones: [Float] = [1, 0.6, 0.4, 0.25, 0.15, 0.1]
        for index in 0..<count {
            let time = Double(index) / rate
            let sung = note(time)
            // Notes fade in and out over a few milliseconds, as a voice does.
            gain += ((sung == nil ? 0 : 1) - gain) * 0.002
            guard let sung else { continue }
            let wobble = vibrato * sin(2 * Double.pi * 5.5 * time) / 100
            phase += 2 * Double.pi * hertz(sung + wobble) / rate
            if phase > 2 * Double.pi * 64 { phase -= 2 * Double.pi * 64 }
            var sample: Float = 0
            for (overtone, weight) in overtones.enumerated() { sample += weight * Float(sin(phase * Double(overtone + 1))) }
            samples[index] = sample * gain * level / 2
        }
        return samples
    }

    /// The record: its own singer on the tune, a bass and chords under it,
    /// and a drum of noise on every beat.
    static let song = record()

    /// A record with its parts turned up, down or off: `lead` is the singer's
    /// level, `band` multiplies the chords, and `staccato` chops them short.
    static func record(lead: Float = 0.25, band: Float = 1, chords: [[Int]] = Stage.chords, drums: Bool = true,
                       staccato: Bool = false, tune: (Double) -> Double? = { note(at: $0) }) -> [Float] {
        var mix = lead > 0 ? voice(level: lead, vibrato: 15, note: tune) : [Float](repeating: 0, count: Int(duration * rate))
        let count = mix.count
        var dice = Dice(state: 99)
        var phases = [Double](repeating: 0, count: 4)
        for index in 0..<count {
            let time = Double(index) / rate
            let chord = chords[Int(time / lineLength) % chords.count]
            let gate: Float = !staccato || time.truncatingRemainder(dividingBy: 0.5) < 0.2 ? band : 0
            var sample: Float = 0
            for (voice, note) in chord.enumerated() {
                phases[voice] += 2 * Double.pi * hertz(Double(note)) / rate
                if phases[voice] > 2 * Double.pi * 64 { phases[voice] -= 2 * Double.pi * 64 }
                let weight: Float = voice == 0 ? 0.12 : 0.05
                sample += gate * weight * Float(sin(phases[voice]) + 0.4 * sin(2 * phases[voice]) + 0.2 * sin(3 * phases[voice]))
            }
            let beat = time.truncatingRemainder(dividingBy: 0.5)
            let drum = drums && beat < 0.06 ? Float((dice.unit() - 0.5) * 0.5 * (1 - beat / 0.06)) : 0
            mix[index] += sample + drum
        }
        return mix
    }

    /// The hiss of a room, so silence is never digital.
    static func room(_ samples: inout [Float], level: Float = 0.001, seed: UInt64 = 5) {
        var dice = Dice(state: seed)
        for index in samples.indices { samples[index] += Float(dice.unit() - 0.5) * 2 * level }
    }

    /// Plays the song and the microphone to a listener as the app would:
    /// the microphone in buffers as they fill, the song as a look at its
    /// latest sound fifteen times a second.
    static func perform(microphone: [Float], song: [Float]? = Stage.song, bleed: Float = 0,
                        microphoneRate: Double = Stage.rate) -> NotchKaraokeTake {
        var heard = microphone
        if bleed > 0, let song {
            // The speakers reach the microphone a few milliseconds late.
            let delay = Int(0.008 * rate)
            for index in delay..<min(heard.count, song.count) { heard[index] += bleed * song[index - delay] }
        }
        room(&heard)
        let listener = NotchKaraokeListener(microphoneRate: microphoneRate)
        let buffer = 1_024
        let wanted = NotchKaraokeListener.songSamplesWanted(sampleRate: rate)
        var nextLook = 0.0
        var start = 0
        while start + buffer <= heard.count {
            let time = Double(start + buffer) / rate
            while let song, nextLook <= time {
                let end = min(song.count, Int(nextLook * rate))
                let from = max(0, end - wanted)
                if end > from {
                    song.withUnsafeBufferPointer {
                        listener.hearSong(UnsafeBufferPointer(rebasing: $0[from..<end]), sampleRate: rate, at: nextLook)
                    }
                }
                nextLook += 1.0 / 15
            }
            heard.withUnsafeBufferPointer {
                _ = listener.hearVoice(UnsafeBufferPointer(rebasing: $0[start..<start + buffer]), sampleRate: rate, at: time) { $0 }
            }
            start += buffer
        }
        return listener.take
    }

    static func report(microphone: [Float], song: [Float]? = Stage.song, bleed: Float = 0) -> NotchKaraokeReport {
        NotchKaraokeScoring.report(take: perform(microphone: microphone, song: song, bleed: bleed), lines: lines)
    }
}
