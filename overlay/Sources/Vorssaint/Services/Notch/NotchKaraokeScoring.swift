// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One line of the song as the score reads it: when it is sung, and its words.
struct NotchKaraokeLine: Equatable {
    let start: Double
    let end: Double
    let text: String
}

extension NotchKaraokeLine {
    /// No line is sung for longer than this. What is left before the next
    /// one is the band's.
    static let longest = 10.0

    /// The sung lines of timed lyrics: each from its own time to the next
    /// one's, with the wordless ones that mark a break left out. `offset`
    /// moves every line, as the listener moved the lyrics.
    static func lines(timed: [(time: Double, text: String)], offset: Double, duration: Double) -> [NotchKaraokeLine] {
        guard offset.isFinite else { return [] }
        var lines: [NotchKaraokeLine] = []
        for (index, line) in timed.enumerated() {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, line.time.isFinite else { continue }
            let start = line.time + offset
            let next = index + 1 < timed.count ? timed[index + 1].time + offset : duration > start ? duration : .infinity
            let end = min(next, start + longest)
            if end > start { lines.append(NotchKaraokeLine(start: start, end: end, text: text)) }
        }
        return lines
    }
}

/// What a performance came to. Everything a result card or a line of
/// feedback says is read from here, and nothing in it is audio.
struct NotchKaraokeReport: Equatable, Codable {
    struct Line: Equatable, Codable {
        /// Where the line starts in the song, in seconds.
        let start: Double
        let text: String
        /// How well its notes fitted, 0 to 100.
        let score: Int
    }

    /// 0 to 100, or nil when too little was sung to judge.
    var score: Int?
    var pitch: Int?
    var timing: Int?
    var lines: Int?
    var steadiness: Int?
    /// Whether the notes were compared with the song itself. Without the
    /// song's audio they are held against the scale alone.
    var comparedWithSong = false
    /// How far the voice sat from the notes on the whole, in cents to the
    /// nearest five, sharp positive.
    var tuning = 0
    /// How often a sung note landed on one it was reaching for, past how
    /// often any note would have, 0 to 100. It moves with `pitch`, so a
    /// remark that quotes it never reads against the score beside it.
    var onNotes = 0
    /// How far the notes moved with the song's tune, 0 to 100. Low for a
    /// voice that stays on notes the song's harmony happens to hold.
    var followsTune = 100
    /// How long after a line's start its first note came, in milliseconds
    /// to the nearest fifty. Negative is early.
    var entry = 0
    var linesSung = 0
    var lineCount = 0
    /// How far held notes drifted around their pitch, in cents to the nearest five.
    var waver = 0
    var weakest: Line?
    var best: Line?
    var sungSeconds = 0.0
    /// How much of what sounded like singing was lost under the song the
    /// microphone heard from the speakers, 0 to 100.
    var drowned = 0
}

/// The arithmetic that turns a take into its report. It runs once, when the
/// song is over, with the whole performance in hand: what counts as singing
/// is decided against the quietest moments of the whole take, and what counts
/// as the right note against every other note and moment it could have been.
enum NotchKaraokeScoring {
    /// Less singing than this is not a performance to judge.
    static let minimumSung = 8.0
    /// A voice counts once it stands this far above the room, in decibels,
    /// and this far above what the speakers put into the microphone.
    static let voiceMargin: Float = 8
    static let songMargin: Float = 4
    /// Below this the microphone is hearing nothing worth a pitch.
    static let quietest: Float = -55
    /// No room is taken to be louder than this, however little of the take
    /// was silent.
    static let loudestRoom: Float = -45
    /// Pitch leads the score. Timing and steadiness together can take this
    /// share off it, and lines left unsung this share off what remains.
    static let craftShare = 0.3
    static let unsungShare = 0.75
    /// Entries this far off, all the same way, are the room and not the
    /// singer: wireless headphones play late, and a lyrics file can run early.
    static let forgivenDelay = 0.3
    /// An entry this close to the usual one is on time.
    static let entryTolerance = 0.2
    /// A breath this long before a note makes it an entry.
    static let breath = 0.4
    /// A song this quiet puts nothing into a microphone.
    private static let silent: Float = -60
    /// A note fitting the song this well has landed on one of its notes.
    private static let landing: Float = 0.5
    /// Held against the scale, a note this many cents from one has landed
    /// on it, which a voice wandering at random does this often.
    private static let scaleReach = 30.0
    private static let scaleLuck = scaleReach / 50

    /// How one sung frame sat against the song.
    private struct Mark {
        /// How well the note fits what the song was sounding, 0 to 1.
        var fit: Float = 0
        /// Its distance from the song's nearest note, in cents, sharp positive.
        var offset: Float = 0
        /// How well wrong notes would have fitted at the same moment.
        var chance: Float = 0
        /// How many of those wrong notes would have landed on one of the
        /// song's all the same, 0 to 1.
        var lucky: Float = 0
        /// How well the same note fits the song at other moments, or nil
        /// when there were none to try.
        var elsewhere: Float?
    }

    /// Who the microphone heard.
    struct Hearing {
        /// Which frames are the singer.
        var sung: [Bool]
        /// How much of what sounded like singing stood no clearer of the
        /// song than the speakers alone would, 0 to 1.
        var drowned = 0.0
    }

    static func report(take: NotchKaraokeTake, lines: [NotchKaraokeLine]) -> NotchKaraokeReport {
        var report = NotchKaraokeReport()
        let frames = take.frames
        let frameDuration = take.frameDuration
        guard frameDuration > 0 else { return report }
        let hearing = hearing(frames, song: take.song)
        let sung = hearing.sung
        let voiced = frames.indices.filter { sung[$0] }
        report.sungSeconds = Double(voiced.count) * frameDuration
        report.drowned = Int((100 * hearing.drowned).rounded())
        guard report.sungSeconds >= minimumSung else { return report }

        // Pitch. With the song in hand, how much better the sung notes fit
        // than wrong ones would have, counted only as far as they follow the
        // tune. Without it, how close they keep to the scale.
        let notes = centred(frames, sung: sung)
        let lag = lag(of: voiced, notes: notes, frames: frames, song: take.song)
        var marks = [Mark?](repeating: nil, count: frames.count)
        for index in voiced { marks[index] = mark(notes[index], at: frames[index].time - lag, in: take.song) }
        let compared = voiced.filter { marks[$0] != nil }
        report.comparedWithSong = Double(compared.count) * frameDuration >= minimumSung
        let pitched = report.comparedWithSong ? compared : voiced
        let follows = report.comparedWithSong ? follows(pitched, marks: marks) : 1
        report.followsTune = Int((100 * follows).rounded())
        func quality(_ indices: [Int]) -> Double {
            report.comparedWithSong ? fit(indices, marks: marks) * follows : scaleFit(indices, notes: notes)
        }
        let pitch = quality(pitched)
        report.pitch = Int((100 * pitch).rounded())
        let offsets = pitched.compactMap { offset(of: notes[$0], mark: report.comparedWithSong ? marks[$0] : nil) }
        report.tuning = nearest(5, to: Double(percentile(offsets, 0.5)))
        // A full mix sounds several notes at once, and the scale has one
        // every hundred cents: a note lands by luck often, and luck is not
        // counted.
        let luck = min(0.9, report.comparedWithSong
            ? pitched.reduce(0) { $0 + Double(marks[$1]?.lucky ?? 0) } / Double(pitched.count) : scaleLuck)
        let landed = Double(offsets.count) / Double(pitched.count)
        report.onNotes = Int((100 * max(0, (landed - luck) / (1 - luck))).rounded())

        // Lines. Only the ones the take reached: a song joined halfway is
        // not marked down for its first verse.
        if let first = frames.first?.position, let last = frames.last?.position {
            let reached = lines.filter { $0.start >= Double(first) - 0.5 && $0.end <= Double(last) + 0.5 && $0.end > $0.start }
            var delays: [Double] = []
            var scored: [NotchKaraokeReport.Line] = []
            var sungLines = 0
            for line in reached {
                let singing = frames.indices.filter {
                    sung[$0] && Double(frames[$0].position) >= line.start - 0.3 && Double(frames[$0].position) < line.end
                }
                let needed = max(0.3, min(1, 0.2 * (line.end - line.start)))
                guard Double(singing.count) * frameDuration >= needed else { continue }
                sungLines += 1
                if let delay = entry(of: line, frames: frames, sung: sung, frameDuration: frameDuration) { delays.append(delay) }
                let judged = report.comparedWithSong ? singing.filter { marks[$0] != nil } : singing
                if judged.count >= 8 {
                    scored.append(.init(start: line.start, text: line.text, score: Int((100 * quality(judged)).rounded())))
                }
            }
            if !reached.isEmpty {
                report.lineCount = reached.count
                report.linesSung = sungLines
                report.lines = Int((100 * Double(sungLines) / Double(reached.count)).rounded())
            }
            if delays.count >= 2 {
                let usual = Double(percentile(delays.map { Float($0) }, 0.5))
                report.entry = nearest(50, to: usual * 1_000)
                let forgiven = min(forgivenDelay, max(-forgivenDelay, usual))
                let marks = delays.map { delay -> Double in
                    let off = abs(delay - forgiven)
                    return off <= entryTolerance ? 1 : max(0, 1 - (off - entryTolerance) / 0.8)
                }
                report.timing = Int((100 * marks.reduce(0, +) / Double(marks.count)).rounded())
            }
            // Named only when one line was sung well and another was not.
            if scored.count >= 3, let weakest = scored.min(by: { $0.score < $1.score }),
               let best = scored.max(by: { $0.score < $1.score }), best.score >= 50, best.score - weakest.score >= 15 {
                report.weakest = weakest
                report.best = best
            }
        }

        // Steadiness, from the notes held long enough to have one.
        let wavers = heldNotes(frames, sung: sung).map(waver)
        if wavers.count >= 3 {
            let waver = Double(percentile(wavers.map { Float($0) }, 0.5))
            report.waver = nearest(5, to: waver)
            report.steadiness = Int((100 * min(1, max(0, (40 - waver) / 32))).rounded())
        }

        var total = pitch
        let craft = [report.timing, report.steadiness].compactMap { $0 }
        if !craft.isEmpty {
            total *= 1 - craftShare * (1 - Double(craft.reduce(0, +)) / Double(100 * craft.count))
        }
        if report.lineCount > 0 {
            total *= 1 - unsungShare * (1 - Double(report.linesSung) / Double(report.lineCount))
        }
        report.score = Int((100 * total).rounded())
        return report
    }

    // MARK: Who is singing

    /// Which frames are the singer. The room's hum sets one floor. The song
    /// coming out of the speakers sets another: the least the microphone
    /// ever stood above the song it was hearing is how much of the song it
    /// hears, and a voice has to rise above that.
    static func hearing(_ frames: [NotchKaraokeFrame], song: [NotchKaraokeChroma]) -> Hearing {
        var hearing = Hearing(sung: [Bool](repeating: false, count: frames.count))
        guard frames.count >= 8 else { return hearing }
        let floor = min(loudestRoom, percentile(frames.map(\.level), 0.05))
        let echo = echo(frames, song: song)
        // The song's quietest and loudest around the moment each frame
        // would be hearing, were it hearing the speakers.
        var loudest = [Float?](repeating: nil, count: frames.count)
        var gaps: [Float] = []
        for (index, frame) in frames.enumerated() where frame.time.isFinite {
            let levels = song[readings(song, around: frame.time - echo)].map(\.level)
            guard let low = levels.min(), let high = levels.max() else { continue }
            loudest[index] = high
            if low > silent { gaps.append(frame.level - low) }
        }
        let leak: Float? = gaps.count >= 30 ? percentile(gaps, 0.02) : nil

        var drowned = 0
        var clear = 0
        for (index, frame) in frames.enumerated() {
            guard frame.note > 0, Double(frame.clarity) >= NotchKaraokeSignal.voicedClarity,
                  frame.time.isFinite, frame.position.isFinite, frame.level.isFinite,
                  frame.level > quietest, frame.level > floor + voiceMargin else { continue }
            if let leak, let song = loudest[index], song > silent, frame.level <= song + leak + songMargin {
                drowned += 1
            } else {
                hearing.sung[index] = true
                clear += 1
            }
        }
        if drowned + clear > 0 { hearing.drowned = Double(drowned) / Double(drowned + clear) }
        // A lone frame or two is a click or a consonant, not a note.
        var index = 0
        while index < hearing.sung.count {
            guard hearing.sung[index] else { index += 1; continue }
            var end = index
            while end < hearing.sung.count, hearing.sung[end] { end += 1 }
            if end - index < 3 { for blip in index..<end { hearing.sung[blip] = false } }
            index = end
        }
        return hearing
    }

    /// How long after the song is read the microphone hears it from the
    /// speakers, in seconds: the delay at which the two levels rise and fall
    /// together most. With headphones on there is nothing to find, and any
    /// answer does.
    private static func echo(_ frames: [NotchKaraokeFrame], song: [NotchKaraokeChroma]) -> Double {
        var best = (delay: 0.0, likeness: -Double.infinity)
        for step in 0...12 {
            let delay = Double(step) / 30
            var count = 0.0
            var sums = (voice: 0.0, song: 0.0, voices: 0.0, songs: 0.0, both: 0.0)
            for frame in frames where frame.time.isFinite {
                let near = readings(song, from: frame.time - delay - 0.034, to: frame.time - delay + 0.034)
                guard let reading = song[near].first else { continue }
                let voice = Double(max(silent, frame.level))
                let sound = Double(max(silent, reading.level))
                count += 1
                sums.voice += voice
                sums.song += sound
                sums.voices += voice * voice
                sums.songs += sound * sound
                sums.both += voice * sound
            }
            guard count >= 30 else { continue }
            let spread = (sums.voices - sums.voice * sums.voice / count) * (sums.songs - sums.song * sums.song / count)
            guard spread > 0 else { continue }
            let likeness = (sums.both - sums.voice * sums.song / count) / spread.squareRoot()
            if likeness > best.likeness { best = (delay, likeness) }
        }
        return best.delay
    }

    /// Each sung frame's note with a vibrato averaged out of it: the mean of
    /// the notes around it that belong to the same one. A voice that swings
    /// evenly about a note is on it.
    private static func centred(_ frames: [NotchKaraokeFrame], sung: [Bool]) -> [Float] {
        var notes = frames.map(\.note)
        for index in frames.indices where sung[index] {
            let own = frames[index].note
            var sum: Float = 0
            var count: Float = 0
            for near in max(0, index - 2)...min(frames.count - 1, index + 2)
            where sung[near] && abs(frames[near].note - own) < 1.2 {
                sum += frames[near].note
                count += 1
            }
            notes[index] = sum / count
        }
        return notes
    }

    // MARK: The song around a frame

    /// The song's readings from `earliest` to `latest`.
    private static func readings(_ song: [NotchKaraokeChroma], from earliest: Double, to latest: Double) -> Range<Int> {
        var low = 0
        var high = song.count
        while low < high {
            let middle = (low + high) / 2
            if song[middle].time < earliest { low = middle + 1 } else { high = middle }
        }
        var end = low
        while end < song.count, song[end].time <= latest { end += 1 }
        return low..<end
    }

    /// The readings a voice could be following at `time`, once the take's
    /// delay is taken off it.
    private static func readings(_ song: [NotchKaraokeChroma], around time: Double) -> Range<Int> {
        readings(song, from: time - NotchKaraokeSignal.lagTolerance, to: time + NotchKaraokeSignal.lagTolerance)
    }

    private static func cents(_ note: Float) -> Double {
        let note = Double(note)
        return (note - 12 * (note / 12).rounded(.down)) * 100
    }

    /// How far behind the song the singer ran, in seconds: the delay at
    /// which their notes fit it best. One delay for the whole take, since
    /// headphones and a singer's habit do not change mid-song.
    private static func lag(of voiced: [Int], notes: [Float], frames: [NotchKaraokeFrame],
                            song: [NotchKaraokeChroma]) -> Double {
        var best = (lag: 0.0, fit: -1.0)
        for lag in NotchKaraokeSignal.lags {
            var fit = 0.0
            for index in voiced {
                let cents = cents(notes[index])
                fit += Double(song[readings(song, around: frames[index].time - lag)].reduce(0) {
                    max($0, $1.fit(cents: cents).value)
                })
            }
            if fit > best.fit { best = (lag, fit) }
        }
        return best.lag
    }

    /// How `note` sat against the song around `time`, or nil while the song
    /// was silent or unread.
    private static func mark(_ note: Float, at time: Double, in song: [NotchKaraokeChroma]) -> Mark? {
        let heard = readings(song, around: time)
        guard song[heard].contains(where: { !$0.notes.isEmpty }) else { return nil }
        let cents = cents(note)
        var mark = Mark()
        for reading in song[heard] {
            let fit = reading.fit(cents: cents)
            if fit.value > mark.fit { mark.fit = fit.value; mark.offset = Float(fit.offset) }
        }
        // The wrong notes get the same leniency in time as the right one.
        for shift in NotchKaraokeSignal.controlShifts {
            let fit = song[heard].reduce(0) { max($0, $1.fit(cents: cents + shift).value) }
            mark.chance += fit
            if fit >= landing { mark.lucky += 1 }
        }
        mark.chance /= Float(NotchKaraokeSignal.controlShifts.count)
        mark.lucky /= Float(NotchKaraokeSignal.controlShifts.count)
        var elsewhere: Float = 0
        var tried: Float = 0
        for delay in NotchKaraokeSignal.controlDelays {
            let other = readings(song, around: time + delay)
            guard song[other].contains(where: { !$0.notes.isEmpty }) else { continue }
            elsewhere += song[other].reduce(0) { max($0, $1.fit(cents: cents).value) }
            tried += 1
        }
        if tried > 0 { mark.elsewhere = elsewhere / tried }
        return mark
    }

    // MARK: Pitch

    /// From 0 for notes no better than wrong ones to 1 for notes on the song's.
    private static func fit(_ indices: [Int], marks: [Mark?]) -> Double {
        var fit = 0.0
        var chance = 0.0
        var count = 0.0
        for index in indices {
            guard let mark = marks[index] else { continue }
            fit += Double(mark.fit)
            chance += Double(mark.chance)
            count += 1
        }
        guard count > 0 else { return 0 }
        fit /= count
        chance = min(0.9, chance / count)
        return min(1, max(0, (fit - chance) / (1 - chance)))
    }

    /// Whether the notes follow the tune, from 0 to 1. Notes that fit the
    /// song no better where they were sung than a bar away are riding its
    /// harmony. Notes halfway from there to a perfect fit follow it in full:
    /// a real tune repeats itself, and is not marked down for that.
    private static func follows(_ indices: [Int], marks: [Mark?]) -> Double {
        var fit = 0.0
        var elsewhere = 0.0
        var count = 0.0
        for index in indices {
            guard let mark = marks[index], let other = mark.elsewhere else { continue }
            fit += Double(mark.fit)
            elsewhere += Double(other)
            count += 1
        }
        // Too short a take to have other moments is taken at its word.
        guard count >= 30 else { return 1 }
        fit /= count
        elsewhere /= count
        // A song that sounds the same notes all the way through leaves
        // little to tell by, and the little there is has to show.
        return min(1, max(0, (fit - elsewhere) / max(0.1, 0.5 * (1 - elsewhere))))
    }

    /// Held against the scale, a note is at most fifty cents from one. A
    /// voice wandering at random averages twenty-five.
    private static func scaleFit(_ indices: [Int], notes: [Float]) -> Double {
        guard !indices.isEmpty else { return 0 }
        let distance = indices.reduce(0) { $0 + abs(scaleOffset(notes[$1])) } / Double(indices.count)
        return min(1, max(0, (25 - distance) / 17))
    }

    /// How far a sung note sat from the one it was reaching for, or nil
    /// when it landed on none: no note the song sounded, or between two of
    /// the scale's.
    private static func offset(of note: Float, mark: Mark?) -> Float? {
        guard let mark else {
            let offset = scaleOffset(note)
            return abs(offset) <= scaleReach ? Float(offset) : nil
        }
        return mark.fit >= landing ? mark.offset : nil
    }

    /// Cents from the nearest note of the scale, sharp positive.
    private static func scaleOffset(_ note: Float) -> Double {
        (Double(note) - Double(note).rounded()) * 100
    }

    // MARK: Timing

    /// How long after the line's start the voice came in, for a voice that
    /// came in after a breath. One singing straight through from the line
    /// before has no entry to time.
    private static func entry(of line: NotchKaraokeLine, frames: [NotchKaraokeFrame], sung: [Bool],
                              frameDuration: Double) -> Double? {
        let quiet = max(1, Int((breath / frameDuration).rounded(.up)))
        let latest = min(line.end, line.start + 3)
        guard var index = frames.firstIndex(where: { Double($0.position) >= line.start - breath }) else { return nil }
        while index < frames.count, Double(frames[index].position) < latest {
            if sung[index], index >= quiet, !sung[(index - quiet)..<index].contains(true) {
                // A frame is stamped where it ends, and a note fills most of
                // one before it is heard as a note.
                return Double(frames[index].position) - frameDuration - line.start
            }
            index += 1
        }
        return nil
    }

    // MARK: Steadiness

    /// The stretches where the voice stayed on one note for a quarter of a
    /// second or more, each as its notes in order.
    private static func heldNotes(_ frames: [NotchKaraokeFrame], sung: [Bool]) -> [[Float]] {
        var notes: [[Float]] = []
        var current: [Float] = []
        func close() {
            if current.count >= 8 { notes.append(current) }
            current.removeAll(keepingCapacity: true)
        }
        for index in frames.indices {
            guard sung[index] else { close(); continue }
            let note = frames[index].note
            // Against its last second, so a long note costs no more to follow than a short one.
            if !current.isEmpty, abs(note - percentile(Array(current.suffix(32)), 0.5)) > 0.7 { close() }
            current.append(note)
        }
        close()
        return notes
    }

    /// How far a held note drifted, in cents, once a vibrato is averaged out
    /// of it: a wide, even vibrato is singing, a note that sags is not.
    private static func waver(_ note: [Float]) -> Double {
        let steady = Array(note.dropFirst(2).dropLast(2))
        guard steady.count >= 4 else { return 0 }
        var smooth: [Double] = []
        for index in steady.indices {
            let window = steady[max(0, index - 2)...min(steady.count - 1, index + 2)]
            smooth.append(Double(window.reduce(0, +)) / Double(window.count))
        }
        let mean = smooth.reduce(0, +) / Double(smooth.count)
        let variance = smooth.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(smooth.count)
        return variance.squareRoot() * 100
    }

    // MARK: Arithmetic

    static func percentile(_ values: [Float], _ fraction: Double) -> Float {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let index = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * fraction).rounded())))
        return sorted[index]
    }

    private static func nearest(_ step: Int, to value: Double) -> Int {
        Int((value / Double(step)).rounded()) * step
    }
}

/// The few plain remarks a report earns. Each one names a number from the
/// performance and nothing else: no praise, no paragraph, no guesswork.
enum NotchKaraokeFeedback {
    /// At most `limit` remarks, the most useful first.
    static func bullets(for report: NotchKaraokeReport, strings: NotchKaraokeStrings, limit: Int = 4) -> [String] {
        guard report.score != nil else {
            return [report.drowned >= 50 ? strings.feedbackDrowned : strings.feedbackTooShort]
        }
        // Each remark carries how much it matters: the points it is costing.
        // What the pitch was judged against, and the pitch, always lead.
        var remarks: [(weight: Int, text: String)] = []
        if !report.comparedWithSong { remarks.append((102, strings.feedbackScaleOnly)) }
        if report.onNotes < 50 {
            remarks.append((101, String(format: strings.feedbackOffNotes, 100 - report.onNotes)))
        } else if abs(report.tuning) >= 25 {
            let format = report.tuning < 0 ? strings.feedbackFlat : strings.feedbackSharp
            remarks.append((101, String(format: format, abs(report.tuning))))
        } else if report.followsTune < 50 || (report.pitch ?? 100) < 50 {
            // Notes that land while the pitch stays low are landing on the
            // song's harmony, not on its tune.
            remarks.append((101, strings.feedbackOffTune))
        } else {
            remarks.append((101, String(format: strings.feedbackOnNotes, report.onNotes)))
        }
        if report.drowned >= 30 { remarks.append((report.drowned, strings.feedbackDrowned)) }
        if let timing = report.timing {
            // Late or early only past what is forgiven, where it cost marks.
            if timing >= 95 {
                remarks.append((100 - timing, strings.feedbackOnTime))
            } else if abs(report.entry) > Int(NotchKaraokeScoring.forgivenDelay * 1_000) {
                let format = report.entry > 0 ? strings.feedbackLate : strings.feedbackEarly
                remarks.append((100 - timing, String(format: format, abs(report.entry))))
            } else {
                remarks.append((100 - timing, strings.feedbackUneven))
            }
        }
        if let lines = report.lines, report.linesSung < report.lineCount {
            remarks.append((100 - lines, String(format: strings.feedbackLines, report.linesSung, report.lineCount)))
        }
        if let weakest = report.weakest {
            remarks.append((max(0, 75 - weakest.score), String(format: strings.feedbackWeakest, clock(weakest.start),
                                                               snippet(weakest.text), weakest.score)))
        }
        if let steadiness = report.steadiness {
            remarks.append((100 - steadiness, steadiness >= 70 ? strings.feedbackSteady
                            : String(format: strings.feedbackWaver, report.waver)))
        }
        if let best = report.best {
            remarks.append((5, String(format: strings.feedbackBest, clock(best.start), snippet(best.text), best.score)))
        }
        // The order they were written in breaks ties, so a report always
        // reads the same way.
        let chosen = remarks.enumerated().sorted {
            $0.element.weight != $1.element.weight ? $0.element.weight > $1.element.weight : $0.offset < $1.offset
        }.prefix(max(1, limit))
        return chosen.sorted { $0.offset < $1.offset }.map(\.element.text)
    }

    /// A place in the song as a player writes it.
    static func clock(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// The first words of a line, enough to recognise it.
    static func snippet(_ text: String, limit: Int = 28) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        guard line.count > limit else { return line }
        let cut = line.prefix(limit)
        let words = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return words.trimmingCharacters(in: .whitespaces) + "…"
    }
}
