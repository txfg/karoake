// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The listening half of karaoke, kept free of Core Audio and AVFoundation so
/// the tests can sing to it: a voice becomes a pitch, the song becomes the
/// notes it is sounding, and the two are compared a frame at a time. The song
/// is read as it plays, vocals and all. Nothing here separates or removes a
/// voice, which would cost far more than a notch should.
enum NotchKaraokeSignal {
    /// Both the voice and the song are brought near this rate before any
    /// analysis. A sung note and the harmonics that place it sit well below
    /// its Nyquist limit, and every transform shrinks with the rate.
    static let analysisRate = 16_000.0
    /// Pitch classes are kept in steps of twenty cents: fine enough to tell
    /// a flat note from a true one, coarse enough to stay a short list.
    static let binsPerSemitone = 5
    static let chromaBins = 12 * binsPerSemitone
    static let centsPerBin = 100.0 / Double(binsPerSemitone)
    /// Sung notes run from a low bass to a high soprano.
    static let voiceRange = 70.0...1_000.0
    /// How sure the tracker must be before a frame counts as a sung note.
    static let voicedClarity = 0.55
    /// A singer follows what they hear, and the song reaches the speaker a
    /// moment after it is read. How long a moment is one number for a whole
    /// take, found among these, in seconds: the one the sung notes fit best.
    static let lags: [Double] = [-0.05, 0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35]
    /// Around that delay a sung frame may be this early or late and still
    /// be held against the same notes.
    static let lagTolerance = 0.1
    /// A song's note counts in full once it is this strong beside the frame's
    /// strongest, so a melody under a loud bass line is still the melody.
    static let fullSalience: Float = 0.6
    /// The wrong notes a sung frame is also tried on, in cents. How well they
    /// fit is what a careless singer would score on this song at this moment,
    /// and the pitch score is counted from there.
    static let controlShifts: [Double] = [100, 200, 600, 1_000, 1_100]
    /// The wrong moments it is tried on as well, in seconds. A note that
    /// fits the song as well a bar away as where it was sung is the song's
    /// harmony, which a drone can sit on, and not its tune. Uneven on
    /// purpose, so no tempo lines all of them up with a repeating phrase.
    static let controlDelays: [Double] = [-3.1, -1.7, -0.9, 0.9, 1.7, 3.1]

    /// How many samples to keep one of, to bring `sampleRate` near the
    /// analysis rate without ever raising it.
    static func decimation(for sampleRate: Double) -> Int {
        guard sampleRate.isFinite, sampleRate > 0 else { return 1 }
        return max(1, Int((sampleRate / analysisRate).rounded()))
    }

    static func midi(_ frequency: Double) -> Double { 69 + 12 * log2(frequency / 440) }

    /// A level relative to full scale, in decibels, with silence at -120.
    static func decibels(_ level: Float) -> Float {
        level > 0.000_001 ? 20 * log10(level) : -120
    }

    /// The root mean square of a block of samples.
    static func level(of samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        return (sum / Float(samples.count)).squareRoot()
    }
}

/// A radix-two Fourier transform whose tables are built once.
struct NotchKaraokeFFT {
    let size: Int
    private let cosines: [Float]
    private let sines: [Float]
    private let reversed: [Int]

    /// `size` is raised to a power of two.
    init(size requested: Int) {
        var size = 2
        while size < requested { size <<= 1 }
        self.size = size
        var cosines = [Float](repeating: 0, count: size / 2)
        var sines = [Float](repeating: 0, count: size / 2)
        for index in 0..<size / 2 {
            let angle = -2 * Double.pi * Double(index) / Double(size)
            cosines[index] = Float(cos(angle))
            sines[index] = Float(sin(angle))
        }
        self.cosines = cosines
        self.sines = sines
        var reversed = [Int](repeating: 0, count: size)
        var bits = 0
        while (1 << bits) < size { bits += 1 }
        for index in 0..<size {
            var value = index
            var result = 0
            for _ in 0..<bits {
                result = (result << 1) | (value & 1)
                value >>= 1
            }
            reversed[index] = result
        }
        self.reversed = reversed
    }

    /// Transforms in place. Both buffers hold `size` values.
    func forward(real: inout [Float], imaginary: inout [Float]) {
        guard real.count == size, imaginary.count == size else { return }
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                cosines.withUnsafeBufferPointer { cosines in
                    sines.withUnsafeBufferPointer { sines in
                        reversed.withUnsafeBufferPointer { reversed in
                            for index in 0..<size where reversed[index] > index {
                                let other = reversed[index]
                                swap(&real[index], &real[other])
                                swap(&imaginary[index], &imaginary[other])
                            }
                            var span = 2
                            while span <= size {
                                let half = span / 2
                                let stride = size / span
                                var start = 0
                                while start < size {
                                    for offset in 0..<half {
                                        let cosine = cosines[offset * stride]
                                        let sine = sines[offset * stride]
                                        let upper = start + offset
                                        let lower = upper + half
                                        let turnedReal = real[lower] * cosine - imaginary[lower] * sine
                                        let turnedImaginary = real[lower] * sine + imaginary[lower] * cosine
                                        real[lower] = real[upper] - turnedReal
                                        imaginary[lower] = imaginary[upper] - turnedImaginary
                                        real[upper] += turnedReal
                                        imaginary[upper] += turnedImaginary
                                    }
                                    start += span
                                }
                                span <<= 1
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Brings samples down to the analysis rate: a short low-pass against
/// aliasing, then one sample kept in every few.
struct NotchKaraokeDecimator {
    let factor: Int
    /// The rate of what comes out.
    let outputRate: Double
    private let taps: [Float]
    private var pending: [Float] = []

    init(sampleRate: Double) {
        factor = NotchKaraokeSignal.decimation(for: sampleRate)
        outputRate = sampleRate.isFinite && sampleRate > 0 ? sampleRate / Double(factor) : NotchKaraokeSignal.analysisRate
        guard factor > 1 else { taps = [1]; return }
        // A windowed sinc with its edge just under the new Nyquist limit.
        let count = 8 * factor + 1
        let cutoff = 0.45 / Double(factor)
        var taps = [Float](repeating: 0, count: count)
        var sum = 0.0
        for index in 0..<count {
            let offset = Double(index - count / 2)
            let sinc = offset == 0 ? 2 * cutoff : sin(2 * Double.pi * cutoff * offset) / (Double.pi * offset)
            let window = 0.54 - 0.46 * cos(2 * Double.pi * Double(index) / Double(count - 1))
            taps[index] = Float(sinc * window)
            sum += sinc * window
        }
        self.taps = taps.map { $0 / Float(sum) }
    }

    /// Appends what a stream's next buffer yields to `output`. The tail a
    /// buffer leaves is carried into the next, so they join seamlessly.
    mutating func process(_ input: UnsafeBufferPointer<Float>, into output: inout [Float]) {
        guard factor > 1 else { output.append(contentsOf: input); return }
        pending.append(contentsOf: input)
        let used = pending.withUnsafeBufferPointer { reduce($0, into: &output) }
        pending.removeFirst(used)
    }

    /// Appends what a block yields to `output`, and says how many of its
    /// samples that used up. The block stands alone: nothing is carried.
    @discardableResult
    func reduce(_ input: UnsafeBufferPointer<Float>, into output: inout [Float]) -> Int {
        guard factor > 1 else { output.append(contentsOf: input); return input.count }
        let count = taps.count
        var position = 0
        taps.withUnsafeBufferPointer { taps in
            while position + count <= input.count {
                var sum: Float = 0
                for tap in 0..<count { sum += input[position + tap] * taps[tap] }
                output.append(sum)
                position += factor
            }
        }
        return position
    }
}

/// One sung frame: how high, and how sure.
struct NotchKaraokePitch: Equatable {
    let frequency: Double
    /// From 0 to 1. A clean held vowel reads above 0.9, a breath or a
    /// consonant far below.
    let clarity: Double
}

/// Finds the pitch of a voice with the McLeod method: the normalised
/// autocorrelation of a frame, and the first of its peaks that stands nearly
/// as tall as the tallest. Picking the first, rather than the tallest, is
/// what keeps a note from being read an octave low.
final class NotchKaraokePitchTracker {
    let window: Int
    private let sampleRate: Double
    private let fft: NotchKaraokeFFT
    private let shortestLag: Int
    private let longestLag: Int
    private var real: [Float]
    private var imaginary: [Float]
    private var correlation: [Float]

    init(sampleRate: Double, window: Int) {
        self.sampleRate = sampleRate
        self.window = window
        fft = NotchKaraokeFFT(size: window * 2)
        shortestLag = max(2, Int(sampleRate / NotchKaraokeSignal.voiceRange.upperBound))
        longestLag = min(window / 2, Int(sampleRate / NotchKaraokeSignal.voiceRange.lowerBound) + 1)
        real = [Float](repeating: 0, count: fft.size)
        imaginary = [Float](repeating: 0, count: fft.size)
        correlation = [Float](repeating: 0, count: window / 2 + 2)
    }

    /// The pitch of `window` samples, or nil when no lag repeats.
    func pitch(of frame: UnsafeBufferPointer<Float>) -> NotchKaraokePitch? {
        guard frame.count == window, shortestLag + 1 < longestLag else { return nil }
        for index in 0..<fft.size {
            real[index] = index < window ? frame[index] : 0
            imaginary[index] = 0
        }
        // Autocorrelation through the power spectrum. The frame is padded to
        // twice its length, so no lag wraps around onto another.
        fft.forward(real: &real, imaginary: &imaginary)
        for index in 0..<fft.size {
            real[index] = real[index] * real[index] + imaginary[index] * imaginary[index]
            imaginary[index] = 0
        }
        fft.forward(real: &real, imaginary: &imaginary)
        let scale = 1 / Float(fft.size)
        // The energy the two overlapping halves share shrinks with the lag.
        var energy: Float = 0
        for sample in frame { energy += sample * sample }
        guard energy > 0 else { return nil }
        var shared = 2 * energy
        for lag in 0...longestLag + 1 {
            if lag > 0 {
                let leaving = frame[lag - 1]
                let entering = frame[window - lag]
                shared -= leaving * leaving + entering * entering
            }
            correlation[lag] = shared > 0 ? min(1, max(-1, 2 * real[lag] * scale / shared)) : 0
        }
        // Peaks count only after the correlation has first fallen through
        // zero, which leaves the trivial peak at no lag behind. Each stretch
        // above zero has one, unless it is still climbing where the lags end.
        var lag = 1
        while lag <= longestLag, correlation[lag] > 0 { lag += 1 }
        var peaks: [(lag: Int, value: Float)] = []
        var tallest: Float = 0
        while lag <= longestLag {
            guard correlation[lag] > 0 else { lag += 1; continue }
            var best = lag
            while lag <= longestLag, correlation[lag] > 0 {
                if correlation[lag] > correlation[best] { best = lag }
                lag += 1
            }
            guard best >= shortestLag, correlation[best] >= correlation[best + 1],
                  correlation[best] > correlation[best - 1] else { continue }
            peaks.append((best, correlation[best]))
            tallest = max(tallest, correlation[best])
        }
        guard let chosen = peaks.first(where: { $0.value >= 0.9 * tallest }) else { return nil }
        // A parabola through the peak and its neighbours places it between samples.
        let before = Double(correlation[chosen.lag - 1])
        let peak = Double(correlation[chosen.lag])
        let after = Double(correlation[chosen.lag + 1])
        let curve = before - 2 * peak + after
        let shift = curve < 0 ? min(0.5, max(-0.5, 0.5 * (before - after) / curve)) : 0
        let frequency = sampleRate / (Double(chosen.lag) + shift)
        guard frequency.isFinite, NotchKaraokeSignal.voiceRange.contains(frequency) else { return nil }
        return NotchKaraokePitch(frequency: frequency, clarity: min(1, max(0, peak)))
    }
}

/// The notes a song is sounding at one moment, folded into one octave.
struct NotchKaraokeChroma {
    /// One sounding note: where it sits above C, in cents, and how strongly
    /// it stands out, from 0 to 1.
    struct Note: Equatable {
        let cents: Double
        let strength: Float
    }

    /// Empty while the song is silent.
    let notes: [Note]
    /// The song's level over its latest moment, about as long as one sung
    /// frame, in decibels relative to full scale.
    let level: Float
    /// When it was read, on the clock the sung frames are read on.
    let time: Double

    /// `salience` says how far each pitch class stands out beside the
    /// strongest, from 0 to 1. Its local peaks are the notes, each placed
    /// between bins where its neighbours lean one way.
    init(salience: [Float], level: Float, time: Double) {
        let bins = salience.count
        var notes: [Note] = []
        for bin in 0..<bins where salience[bin] > 0.1 {
            let before = salience[(bin + bins - 1) % bins]
            let after = salience[(bin + 1) % bins]
            let here = salience[bin]
            // Of two equal neighbours the earlier one is the peak.
            guard here > before, here >= after else { continue }
            let curve = Double(before - 2 * here + after)
            let lean = curve < 0 ? min(0.5, max(-0.5, 0.5 * Double(before - after) / curve)) : 0
            notes.append(Note(cents: (Double(bin) + lean) * NotchKaraokeSignal.centsPerBin,
                              strength: min(1, here / NotchKaraokeSignal.fullSalience)))
        }
        self.notes = notes
        self.level = level
        self.time = time
    }

    /// How well a note `cents` above C fits, with the song's nearest note's
    /// distance from it in cents, positive when the sung note is sharp. A
    /// note within thirty cents of one the song sounds fits in full, and the
    /// fit is gone a little short of the next semitone.
    func fit(cents: Double) -> (value: Float, offset: Double) {
        var best: Float = 0
        var bestOffset = 0.0
        for note in notes {
            var offset = (cents - note.cents).truncatingRemainder(dividingBy: 1_200)
            if offset > 600 { offset -= 1_200 } else if offset < -600 { offset += 1_200 }
            let distance = abs(offset)
            guard distance < 80 else { continue }
            let value = note.strength * Float(distance <= 30 ? 1 : 1 - (distance - 30) / 50)
            if value > best { best = value; bestOffset = offset }
        }
        return (best, bestOffset)
    }
}

/// Reads the notes out of the song itself: a long transform, then for every
/// note a voice could sing, the sum of the spectrum at that note's harmonics.
/// A sung or played note stands out where its harmonics line up, drums and
/// noise line up nowhere, and folding the octaves together leaves which
/// notes are sounding without needing to know who is making them.
final class NotchKaraokeReference {
    static let harmonics = 5
    /// Long enough to tell a low note from its neighbour a semitone away.
    static let size = 4096
    private static let lowestNote = 36   // C2
    private static let highestNote = 84  // C6

    private let fft: NotchKaraokeFFT
    private let sampleRate: Double
    private let window: [Float]
    private var real: [Float]
    private var imaginary: [Float]
    private var magnitudes: [Float]
    /// For each candidate note, the spectrum bins of its harmonics.
    private let harmonicBins: [[Float]]

    init(sampleRate: Double, size: Int = NotchKaraokeReference.size) {
        self.sampleRate = sampleRate
        fft = NotchKaraokeFFT(size: size)
        let count = fft.size
        let step = 2 * Double.pi / Double(count - 1)
        window = (0..<count).map { (index: Int) -> Float in Float(0.5 - 0.5 * cos(step * Double(index))) }
        real = [Float](repeating: 0, count: count)
        imaginary = [Float](repeating: 0, count: count)
        magnitudes = [Float](repeating: 0, count: count / 2)
        let steps = (Self.highestNote - Self.lowestNote) * NotchKaraokeSignal.binsPerSemitone
        let limit = Float(count / 2 - 2)
        harmonicBins = (0..<steps).map { step in
            let note = Double(Self.lowestNote) + Double(step) / Double(NotchKaraokeSignal.binsPerSemitone)
            let frequency = 440 * pow(2, (note - 69) / 12)
            return (1...Self.harmonics).compactMap { harmonic in
                let bin = Float(frequency * Double(harmonic) * Double(count) / sampleRate)
                return bin < limit ? bin : nil
            }
        }
    }

    /// The notes in `samples`, whose last sample is the newest. A shorter
    /// block is read as it is, with less to tell close notes apart, and nil
    /// when it is too short to read. Silence is a reading with no notes.
    func chroma(of samples: UnsafeBufferPointer<Float>, at time: Double) -> NotchKaraokeChroma? {
        let count = fft.size
        let used = min(count, samples.count)
        guard used >= count / 4 else { return nil }
        let start = samples.count - used
        let latest = NotchKaraokeSignal.decibels(
            NotchKaraokeSignal.level(of: UnsafeBufferPointer(rebasing: samples[(samples.count - count / 4)...])))
        let silence = NotchKaraokeChroma(salience: [], level: latest, time: time)
        guard NotchKaraokeSignal.level(of: UnsafeBufferPointer(rebasing: samples[start...])) > 0.000_3 else { return silence }
        // The taper is stretched over what there is, and the rest stays zero.
        for index in 0..<count {
            if index < used {
                let taper = window[used == count ? index : index * (count - 1) / max(1, used - 1)]
                real[index] = samples[start + index] * taper
            } else {
                real[index] = 0
            }
            imaginary[index] = 0
        }
        fft.forward(real: &real, imaginary: &imaginary)
        // The square root tames a loud instrument, so a quieter voice still
        // counts beside it.
        for bin in 0..<count / 2 {
            magnitudes[bin] = (real[bin] * real[bin] + imaginary[bin] * imaginary[bin]).squareRoot().squareRoot()
        }
        let bins = NotchKaraokeSignal.chromaBins
        var folded = [Float](repeating: 0, count: bins)
        for (step, harmonics) in harmonicBins.enumerated() {
            guard !harmonics.isEmpty else { continue }
            var sum: Float = 0
            var weight: Float = 1
            var total: Float = 0
            for bin in harmonics {
                let lower = Int(bin)
                let part = bin - Float(lower)
                sum += weight * (magnitudes[lower] * (1 - part) + magnitudes[lower + 1] * part)
                total += weight
                weight *= 0.8
            }
            // A note whose upper harmonics fall past the spectrum is judged
            // on the ones that are left.
            folded[step % bins] += sum / total
        }
        // What every pitch class has in common is the song's noise and
        // drums. Above that floor, each stands beside the strongest.
        let floor = folded.sorted()[bins / 2]
        guard let peak = folded.max(), peak - floor > 0.000_01 else { return silence }
        for bin in 0..<bins { folded[bin] = max(0, folded[bin] - floor) / (peak - floor) }
        return NotchKaraokeChroma(salience: folded, level: latest, time: time)
    }
}

/// One analysed moment of a performance, small enough to keep every one of
/// a long song.
struct NotchKaraokeFrame: Equatable {
    /// When it was heard, on the clock the song is read on.
    var time: Double
    /// Where the song was, in seconds.
    var position: Float
    /// The sung note as a MIDI number with its fraction, 0 when none was found.
    var note: Float
    var clarity: Float
    /// The microphone's level in decibels relative to full scale.
    var level: Float
}

/// Everything a performance leaves behind: what the voice did, and what the
/// song was sounding meanwhile. No audio is in it.
struct NotchKaraokeTake {
    var frames: [NotchKaraokeFrame] = []
    /// The song's notes in the order they were read.
    var song: [NotchKaraokeChroma] = []
    /// Seconds one frame stands for.
    var frameDuration = 0.032
}

/// Where the song is, as its player last said, for a queue that cannot ask.
struct NotchKaraokeClock: Equatable {
    var elapsed = 0.0
    var rate = 1.0
    var duration = 0.0
    /// When that was read, on the clock the frames are stamped with.
    var readAt = 0.0
    var playing = false

    /// The song's position at `time`, or nil while it is not playing.
    func position(at time: Double) -> Double? {
        guard playing, elapsed.isFinite, rate.isFinite else { return nil }
        let position = max(0, elapsed + max(0, time - readAt) * rate)
        return duration > 0 ? min(duration, position) : position
    }
}

/// Turns the two streams into a take: the microphone as it arrives, and the
/// song as snapshots of its latest sound. It owns no clock and no thread, and
/// every call belongs on one queue. Nothing is judged here. What was sung is
/// held against the song once the performance is over, with all of it in hand.
final class NotchKaraokeListener {
    /// The longest performance kept: about twenty minutes of frames, and of
    /// the song read fifteen times a second.
    static let frameLimit = 40_000
    static let songLimit = 20_000

    private var decimator: NotchKaraokeDecimator
    private var tracker: NotchKaraokePitchTracker
    private var microphoneRate: Double
    private var samples: [Float] = []
    private var hop: Int
    private var reference: NotchKaraokeReference?
    private var songDecimator = NotchKaraokeDecimator(sampleRate: 0)
    private var songRate = 0.0
    private var songSamples: [Float] = []
    private(set) var take = NotchKaraokeTake()
    /// The take is as long as one may be.
    var isFull: Bool { take.frames.count >= Self.frameLimit }

    init(microphoneRate: Double) {
        self.microphoneRate = microphoneRate
        decimator = NotchKaraokeDecimator(sampleRate: microphoneRate)
        let window = Self.window(for: decimator.outputRate)
        tracker = NotchKaraokePitchTracker(sampleRate: decimator.outputRate, window: window)
        hop = window / 2
        take.frameDuration = Double(hop) / decimator.outputRate
        take.frames.reserveCapacity(4_096)
    }

    /// About a fifteenth of a second: two periods of the lowest note, and
    /// short enough to follow a melody.
    private static func window(for rate: Double) -> Int {
        var window = 256
        while Double(window * 2) <= rate * 0.07 { window <<= 1 }
        return window
    }

    /// A microphone that changes its rate mid-song, as a headset does when a
    /// call takes it over, starts a new tracker. The frames already kept stay.
    private func adopt(microphoneRate rate: Double) {
        microphoneRate = rate
        decimator = NotchKaraokeDecimator(sampleRate: rate)
        let window = Self.window(for: decimator.outputRate)
        tracker = NotchKaraokePitchTracker(sampleRate: decimator.outputRate, window: window)
        hop = window / 2
        take.frameDuration = Double(hop) / decimator.outputRate
        samples.removeAll(keepingCapacity: true)
    }

    /// How much of the take there is, as `glimpse(past:)` counts it.
    var heard: NotchKaraokeGlimpse.Mark { .init(frames: take.frames.count, song: take.song.count) }

    /// What the take gained past `mark`, which is moved up to where the take
    /// now ends. A picture only needs its latest moments, so a mark left far
    /// behind is given no more than those.
    func glimpse(past mark: inout NotchKaraokeGlimpse.Mark) -> NotchKaraokeGlimpse {
        let frames = max(mark.frames, take.frames.count - NotchKaraokeGlimpse.most)
        let song = max(mark.song, take.song.count - NotchKaraokeGlimpse.most)
        mark = heard
        return NotchKaraokeGlimpse(frames: Array(take.frames[min(frames, take.frames.count)...]),
                                   song: Array(take.song[min(song, take.song.count)...]))
    }

    /// How many samples of the song, at its own rate, fill one reading.
    static func songSamplesWanted(sampleRate: Double) -> Int {
        let factor = NotchKaraokeSignal.decimation(for: sampleRate)
        return (NotchKaraokeReference.size + 8) * factor + 1
    }

    /// The song's latest sound, oldest sample first, read at `time`.
    func hearSong(_ block: UnsafeBufferPointer<Float>, sampleRate: Double, at time: Double) {
        guard sampleRate.isFinite, sampleRate > 0, take.song.count < Self.songLimit,
              time > take.song.last?.time ?? -.infinity else { return }
        if reference == nil || songRate != sampleRate {
            songDecimator = NotchKaraokeDecimator(sampleRate: sampleRate)
            reference = NotchKaraokeReference(sampleRate: songDecimator.outputRate)
            songRate = sampleRate
        }
        guard let reference else { return }
        songSamples.removeAll(keepingCapacity: true)
        songDecimator.reduce(block, into: &songSamples)
        if let chroma = songSamples.withUnsafeBufferPointer({ reference.chroma(of: $0, at: time) }) {
            take.song.append(chroma)
        }
    }

    /// The microphone's next buffer. `position` says where the song is at a
    /// time on the song's clock, or nil while it is not playing, and
    /// `time` is when the buffer's last sample was heard. Returns the last
    /// frame the buffer completed, for a live meter.
    @discardableResult
    func hearVoice(_ buffer: UnsafeBufferPointer<Float>, sampleRate: Double, at time: Double,
                   position: (Double) -> Double?) -> NotchKaraokeFrame? {
        guard sampleRate.isFinite, sampleRate > 0 else { return nil }
        if sampleRate != microphoneRate { adopt(microphoneRate: sampleRate) }
        decimator.process(buffer, into: &samples)
        let window = tracker.window
        var consumed = 0
        var latest: NotchKaraokeFrame?
        let ready = samples.count >= window ? (samples.count - window) / hop + 1 : 0
        samples.withUnsafeBufferPointer { all in
            for index in 0..<ready {
                let frame = UnsafeBufferPointer(rebasing: all[consumed..<consumed + window])
                // Frames completed earlier in this buffer were heard earlier.
                let heard = time - Double(ready - 1 - index) * take.frameDuration
                if let made = self.frame(frame, at: heard, position: position) { latest = made }
                consumed += hop
            }
        }
        if consumed > 0 { samples.removeFirst(consumed) }
        return latest
    }

    private func frame(_ samples: UnsafeBufferPointer<Float>, at time: Double,
                       position: (Double) -> Double?) -> NotchKaraokeFrame? {
        // A paused song is not being sung to. Nothing is kept, and nothing
        // is spent on the pitch either.
        guard let position = position(time), position.isFinite else { return nil }
        let level = NotchKaraokeSignal.decibels(NotchKaraokeSignal.level(of: samples))
        var made = NotchKaraokeFrame(time: time, position: Float(position), note: 0, clarity: 0, level: level)
        if level > -70, let pitch = tracker.pitch(of: samples) {
            made.note = Float(NotchKaraokeSignal.midi(pitch.frequency))
            made.clarity = Float(pitch.clarity)
        }
        if take.frames.count < Self.frameLimit { take.frames.append(made) }
        return made
    }
}

/// What a take heard in its latest moment, for a page that draws it as it
/// happens: the frames the microphone completed, and the song's readings.
struct NotchKaraokeGlimpse {
    /// How far into a take a page has been shown.
    struct Mark: Equatable {
        var frames = 0
        var song = 0
    }

    /// No moment is longer than this many frames or readings.
    static let most = 256

    var frames: [NotchKaraokeFrame] = []
    var song: [NotchKaraokeChroma] = []
}

/// The last few seconds of a take as a picture is drawn from them: where the
/// voice was, and the notes the song was sounding. It is for the eye alone.
/// Nothing in it outlives its few seconds, and none of it is in a score.
struct NotchKaraokeTrace {
    /// The voice at one moment it held a note.
    struct Point: Equatable {
        let time: Double
        /// A MIDI number with its fraction.
        let note: Float
        /// Cents from the nearest note the song was sounding, sharp positive,
        /// or from the scale's nearest while the song gave none to go by.
        /// Averaged over the note's last moments, so a vibrato around a note
        /// reads as the note.
        let lean: Float
        /// Close enough to that note to be on it.
        let on: Bool
        /// Held against the song itself, heard for long enough to tell a
        /// voice from it. Not so while the scale stands in for the song, or
        /// in a take's first moments.
        var sure = true
    }

    /// A note the song held, from when to when, as cents above C.
    struct Bar: Equatable {
        var start: Double
        var end: Double
        let cents: Double
        var strength: Float
        /// The readings it lasted, and in how many of them it was the
        /// strongest note the song sounded.
        var readings = 1
        var led = 0
        /// The song's strongest note for most of its length: the tune more
        /// often than not, though a bass line or a chord can be louder.
        var leads: Bool { led * 2 > readings }
    }

    /// The seconds a picture shows.
    static let span = 6.0
    /// The semitones it shows above and below its centre: one octave in
    /// all, so each note the song sounds has one place in it.
    static let reach: Float = 6
    /// The song's notes it draws at any one moment: its strongest few.
    static let voices = 3
    /// A reading stands for this long, fifteen being read a second.
    static let reading = 1.0 / 15
    /// A singer follows what they hear, so a sung note is held against what
    /// the song sounded from this long before it to a moment after.
    private static let behind = 0.3
    private static let ahead = 0.1
    /// The microphone is heard for this many frames before the song in it
    /// is told from a voice.
    private static let settled = 30
    /// A voice this many cents from a note is on it. Stricter than the score,
    /// which forgives more: a picture is there to show the difference.
    static let near: Float = 35
    /// Two moments of the voice are the same note carried on when they are
    /// this close, in seconds and in semitones. The line is drawn through
    /// them, and broken anywhere else.
    static let carried = (seconds: 0.1, semitones: Float(1.5))
    /// A note is drawn once it has lasted this many frames. A click or a
    /// consonant reads as a note for one or two, somewhere it never was.
    private static let lasting = 3
    /// A note's lean is averaged over this many frames, about one turn of a
    /// vibrato.
    private static let steadied = 5

    private(set) var voice: [Point] = []
    private(set) var song: [NotchKaraokeChroma] = []
    /// The song's notes as the stretches they were held for, oldest first:
    /// worked out as the song is heard, not each time it is drawn.
    private(set) var bars: [Bar] = []
    /// The note the picture is centred on. It follows the voice's range, a
    /// little at a time, so the line stays in it without the notes jumping.
    private(set) var centre: Float = 57
    /// The least the microphone has stood above the song it was hearing:
    /// how much of the song reaches it from the speakers. It creeps up, so a
    /// volume turned down is forgotten.
    private var leak: Float = .infinity
    private var weighed = 0
    /// The latest moments of the note being sung, as they were heard.
    private var run: [Point] = []
    /// How long that note has lasted, in frames, and what there is of it to
    /// draw once it has lasted long enough.
    private var length = 0
    private var held: [Point] = []

    /// The voice's latest note, while it is no older than a breath.
    func latest(at time: Double) -> Point? {
        guard let last = voice.last, time - last.time < 0.25 else { return nil }
        return last
    }

    /// Takes a moment more of the take, and says which moments of voice
    /// the picture gained by it, oldest first.
    @discardableResult mutating func add(_ glimpse: NotchKaraokeGlimpse) -> [Point] {
        var gained: [Point] = []
        song.append(contentsOf: glimpse.song)
        for frame in glimpse.frames where frame.time.isFinite && frame.level.isFinite {
            guard let heard = point(of: frame) else { continue }
            if let last = run.last, Self.carries(last, heard) {
                run.append(heard)
                if run.count > Self.steadied { run.removeFirst() }
                length += 1
            } else {
                run = [heard]
                held.removeAll(keepingCapacity: true)
                length = 1
            }
            // Only moments held against the same note are averaged: a voice
            // wavering halfway between two is far from both, not on either.
            let aimed = heard.note - heard.lean / 100
            let same = run.filter { abs($0.note - $0.lean / 100 - aimed) < 0.3 }
            let lean = same.reduce(0) { $0 + $1.lean } / Float(same.count)
            let point = Point(time: heard.time, note: heard.note, lean: lean, on: abs(lean) <= Self.near, sure: heard.sure)
            if length < Self.lasting {
                held.append(point)
            } else {
                gained.append(contentsOf: held)
                held.removeAll(keepingCapacity: true)
                gained.append(point)
            }
        }
        voice.append(contentsOf: gained)
        let newest = max(voice.last?.time ?? -.infinity, song.last?.time ?? -.infinity)
        guard newest.isFinite else { return gained }
        let oldest = newest - Self.span - 0.5
        if let first = voice.firstIndex(where: { $0.time >= oldest }) { voice.removeFirst(first) } else { voice.removeAll() }
        if let first = song.firstIndex(where: { $0.time >= oldest }) { song.removeFirst(first) } else { song.removeAll() }
        if !glimpse.song.isEmpty || bars.first.map({ $0.end < oldest }) == true { bars = held(in: song) }
        follow()
        return gained
    }

    mutating func clear() { self = Self() }

    /// Whether `next` is the note `point` was, carried on.
    static func carries(_ point: Point, _ next: Point) -> Bool {
        next.time - point.time < carried.seconds && abs(next.note - point.note) < carried.semitones
    }

    /// A frame as a point of the line, or nil where it holds no sung note:
    /// too quiet, too unsure, or no louder than the song is in the room.
    private mutating func point(of frame: NotchKaraokeFrame) -> Point? {
        var low = Float.infinity
        var high = -Float.infinity
        var lean: Float?
        let cents = (Double(frame.note) - 12 * (Double(frame.note) / 12).rounded(.down)) * 100
        var index = song.count - 1
        while index >= 0, song[index].time >= frame.time - Self.behind {
            let reading = song[index]
            index -= 1
            guard reading.time <= frame.time + Self.ahead else { continue }
            low = min(low, reading.level)
            high = max(high, reading.level)
            for note in reading.notes where note.strength >= 0.5 {
                var offset = (cents - note.cents).truncatingRemainder(dividingBy: 1_200)
                if offset > 600 { offset -= 1_200 } else if offset < -600 { offset += 1_200 }
                if abs(Float(offset)) < abs(lean ?? .infinity) { lean = Float(offset) }
            }
        }
        // The song in the room is learnt from every frame, sung or not.
        let audible = high > -60
        if audible {
            leak = min(leak + 0.02, frame.level - low)
            weighed += 1
        }
        guard frame.note > 0, Double(frame.clarity) >= NotchKaraokeSignal.voicedClarity,
              frame.level > NotchKaraokeScoring.quietest else { return nil }
        if audible, weighed >= Self.settled, frame.level <= high + leak + NotchKaraokeScoring.songMargin { return nil }
        guard let lean else {
            // No song to go by: the scale's own notes stand in for it.
            let off = (frame.note - frame.note.rounded()) * 100
            return Point(time: frame.time, note: frame.note, lean: off, on: abs(off) <= Self.near, sure: false)
        }
        return Point(time: frame.time, note: frame.note, lean: lean, on: abs(lean) <= Self.near,
                     sure: audible && weighed >= Self.settled)
    }

    /// Moves the centre towards where the voice has lately been, once it
    /// has strayed far enough from it to be worth moving for.
    private mutating func follow() {
        let recent = voice.suffix(48).map(\.note)
        guard recent.count >= 8 else { return }
        let middle = NotchKaraokeScoring.percentile(recent, 0.5).rounded()
        guard abs(middle - centre) > 3 else { return }
        centre += max(-0.5, min(0.5, middle - centre))
    }

    /// One reading's note carries on into the next where the two are the
    /// same note, so a held note is one bar and not fifteen a second.
    private func held(in song: [NotchKaraokeChroma]) -> [Bar] {
        var open: [Bar] = []
        var done: [Bar] = []
        for (index, reading) in song.enumerated() {
            let end = index + 1 < song.count ? min(song[index + 1].time, reading.time + 3 * Self.reading)
                : reading.time + Self.reading
            var next: [Bar] = []
            for (rank, note) in reading.notes.filter({ $0.strength >= 0.5 }).sorted(by: { $0.strength > $1.strength })
                .prefix(Self.voices).enumerated() {
                let held = open.firstIndex { bar in
                    var offset = (bar.cents - note.cents).truncatingRemainder(dividingBy: 1_200)
                    if offset > 600 { offset -= 1_200 } else if offset < -600 { offset += 1_200 }
                    return abs(offset) < 35 && bar.end >= reading.time - 0.02
                }
                if let held {
                    var bar = open.remove(at: held)
                    bar.end = end
                    bar.strength = max(bar.strength, note.strength)
                    bar.readings += 1
                    if rank == 0 { bar.led += 1 }
                    next.append(bar)
                } else {
                    next.append(Bar(start: reading.time, end: end, cents: note.cents, strength: note.strength,
                                    led: rank == 0 ? 1 : 0))
                }
            }
            done.append(contentsOf: open)
            open = next
        }
        return done + open
    }

    /// Where a note the song sounds, known only as cents above C, falls in
    /// the picture: in the octave around the centre.
    func note(for cents: Double) -> Float { place(Float(cents / 100)) }

    /// Where a sung note is drawn: in that same octave, beside the song's
    /// note of its name, whichever octave it was sung in.
    func place(_ note: Float) -> Float {
        note + 12 * ((centre - Self.reach - note) / 12).rounded(.up)
    }
}
