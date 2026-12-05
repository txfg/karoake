// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import XCTest
@testable import KaraokeEngine

/// The picture of a take as it is sung: what the page is handed of it, and
/// what the last few seconds come to.
final class KaraokeTraceTests: XCTestCase {
    /// What a page watching a whole take would have seen of the voice.
    private struct Seen {
        var trace = NotchKaraokeTrace()
        var points: [NotchKaraokeTrace.Point] = []
        var on: Double { points.isEmpty ? 0 : Double(points.filter(\.on).count) / Double(points.count) }
        /// Seconds of voice drawn.
        func drawn(_ take: NotchKaraokeTake) -> Double { Double(points.count) * take.frameDuration }
    }

    /// Hands a finished take to a trace a fifteenth of a second at a time,
    /// as the recorder hands a running one to the page.
    private func watch(_ take: NotchKaraokeTake) -> Seen {
        var seen = Seen()
        var frame = 0
        var reading = 0
        var time = 0.0
        let end = max(take.frames.last?.time ?? 0, take.song.last?.time ?? 0)
        while time <= end + NotchKaraokeTrace.reading {
            var glimpse = NotchKaraokeGlimpse()
            while frame < take.frames.count, take.frames[frame].time <= time { glimpse.frames.append(take.frames[frame]); frame += 1 }
            while reading < take.song.count, take.song[reading].time <= time { glimpse.song.append(take.song[reading]); reading += 1 }
            let before = seen.trace.voice.last?.time ?? -.infinity
            seen.trace.add(glimpse)
            seen.points.append(contentsOf: seen.trace.voice.filter { $0.time > before })
            time += NotchKaraokeTrace.reading
        }
        return seen
    }

    func testAVoiceOnTheTuneIsDrawnOnTheSongsNotes() {
        let take = Stage.perform(microphone: Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08).map { $0 - 12 } })
        let seen = watch(take)
        XCTAssertGreaterThan(seen.drawn(take), 20, "the sung notes are drawn")
        XCTAssertGreaterThan(seen.on, 0.85, "and nearly all of them on the song's")
        let leans = seen.points.map { abs($0.lean) }.sorted()
        XCTAssertLessThan(leans[leans.count / 2], 25, "within a vibrato of the note")
    }

    func testAVibratoAroundANoteDoesNotFlickerOffIt() {
        // A wide vibrato on the tune, and the same a little flat: each is
        // one thing all the way through a note, not on and off by turns.
        let wide = Stage.perform(microphone: Stage.voice(vibrato: 45) { Stage.note(at: $0 - 0.08).map { $0 - 12 } })
        XCTAssertGreaterThan(watch(wide).on, 0.85)
        let flat = Stage.perform(microphone: Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08).map { $0 - 12.6 } })
        XCTAssertLessThan(watch(flat).on, 0.25)
    }

    func testAVoiceOffTheTuneIsDrawnOffIt() {
        // A quarter tone under every note: on none of the song's.
        let take = Stage.perform(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 - 12.5 } })
        let seen = watch(take)
        XCTAssertGreaterThan(seen.drawn(take), 20)
        XCTAssertLessThan(seen.on, 0.2, "\(seen.on)")
        let leans = seen.points.map(\.lean).sorted()
        XCTAssertLessThan(abs(abs(leans[leans.count / 2]) - 50), 20, "and half a semitone from the nearest, either way")
    }

    func testTheSongFromTheSpeakersIsNotDrawnAsAVoice() {
        let silent = [Float](repeating: 0, count: Int(Stage.duration * Stage.rate))
        for bleed: Float in [0.15, 0.5] {
            let take = Stage.perform(microphone: silent, bleed: bleed)
            let seen = watch(take)
            // The first second or two pass before the room is known.
            XCTAssertLessThan(seen.drawn(take), 3, "bleed \(bleed): \(seen.drawn(take)) s of nobody singing drawn")
        }
        let voice = Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08).map { $0 - 12 } }
        let take = Stage.perform(microphone: voice, bleed: 0.15)
        XCTAssertGreaterThan(watch(take).drawn(take), 15, "a voice over the speakers still is")
    }

    func testWithNoSongToGoByTheScaleStandsIn() {
        let take = Stage.perform(microphone: Stage.voice { Stage.note(at: $0).map { $0 + 0.4 } }, song: nil)
        let seen = watch(take)
        XCTAssertGreaterThan(seen.drawn(take), 20)
        XCTAssertLessThan(seen.on, 0.2, "forty cents sharp of the scale is off it")
        let leans = seen.points.map(\.lean).sorted()
        XCTAssertEqual(Double(leans[leans.count / 2]), 40, accuracy: 12)
    }

    func testAVoiceWaveringBetweenTwoNotesIsOnNeither() {
        // Halfway between the scale's notes, with a little vibrato: a moment
        // nearer the one above and a moment nearer the one below do not
        // average out to a voice that is on a note.
        let take = Stage.perform(microphone: Stage.voice(vibrato: 15) { Stage.note(at: $0).map { $0 + 0.5 } }, song: nil)
        let seen = watch(take)
        XCTAssertGreaterThan(seen.drawn(take), 20)
        XCTAssertLessThan(seen.on, 0.25, "\(seen.on)")
    }

    func testThePictureKeepsItsLastSecondsAndFollowsTheVoice() {
        // A voice well above where the picture starts.
        let take = Stage.perform(microphone: Stage.voice { Stage.note(at: $0).map { $0 + 12 } })
        let trace = watch(take).trace
        let newest = max(trace.voice.last?.time ?? 0, trace.song.last?.time ?? 0)
        XCTAssertGreaterThanOrEqual(trace.voice.first?.time ?? 0, newest - NotchKaraokeTrace.span - 0.5)
        XCTAssertGreaterThanOrEqual(trace.song.first?.time ?? 0, newest - NotchKaraokeTrace.span - 0.5)
        XCTAssertLessThanOrEqual(trace.song.count, Int((NotchKaraokeTrace.span + 0.5) * 15) + 2)
        let notes = trace.voice.map(\.note)
        XCTAssertFalse(notes.isEmpty)
        for note in notes {
            XCTAssertLessThanOrEqual(abs(note - trace.centre), NotchKaraokeTrace.reach, "the voice is inside the picture")
        }
        // Wherever it is sung, a note has its one place in the picture's
        // octave, beside the song's note of its name.
        for note: Float in [33, 57, 62.4, 81, 96] {
            let place = trace.place(note)
            XCTAssertGreaterThanOrEqual(place, trace.centre - NotchKaraokeTrace.reach)
            XCTAssertLessThan(place, trace.centre + NotchKaraokeTrace.reach)
            XCTAssertEqual((place - note) / 12, ((place - note) / 12).rounded(), accuracy: 0.001)
            XCTAssertEqual(place, trace.note(for: Double(note) * 100), accuracy: 0.001)
        }
        // No note is drawn that did not last: every point has a neighbour.
        for (index, point) in trace.voice.enumerated() {
            let before = index > 0 && NotchKaraokeTrace.carries(trace.voice[index - 1], point)
            let after = index + 1 < trace.voice.count && NotchKaraokeTrace.carries(point, trace.voice[index + 1])
            XCTAssertTrue(before || after, "a lone point at \(point.time)")
        }
        var cleared = trace
        cleared.clear()
        XCTAssertTrue(cleared.voice.isEmpty && cleared.song.isEmpty)
        XCTAssertNil(cleared.latest(at: newest))
    }

    func testAHeldNoteIsOneBar() {
        // One chord, held, and no singer on the record.
        let record = Stage.record(lead: 0, chords: [[48, 60, 64, 67]], drums: false)
        let take = Stage.perform(microphone: [Float](repeating: 0, count: Int(Stage.duration * Stage.rate)), song: record)
        let trace = watch(take).trace
        let bars = trace.bars
        XCTAssertFalse(bars.isEmpty)
        XCTAssertLessThanOrEqual(bars.count, 8, "\(bars.count) bars for three held notes")
        XCTAssertTrue(bars.contains { $0.end - $0.start > 3 }, "a note held for seconds is drawn as long")
        for bar in bars {
            XCTAssertLessThan(bar.start, bar.end)
            XCTAssertTrue([0.0, 400, 700].contains { abs($0 - bar.cents) < 40 }, "\(bar.cents) is a note of the chord")
            // Each has its one place in the picture's octave.
            let note = trace.note(for: bar.cents)
            XCTAssertGreaterThanOrEqual(note, trace.centre - NotchKaraokeTrace.reach)
            XCTAssertLessThan(note, trace.centre + NotchKaraokeTrace.reach)
            XCTAssertEqual(Double(note * 100).truncatingRemainder(dividingBy: 1_200), bar.cents, accuracy: 0.1)
        }
    }

    func testAPageIsHandedOnlyWhatItHasNotSeen() {
        let listener = NotchKaraokeListener(microphoneRate: Stage.rate)
        let voice = Stage.voice(duration: 12) { _ in 57 }
        var mark = listener.heard
        XCTAssertEqual(mark, .init())
        var handed = 0
        var start = 0
        while start + 1_024 <= voice.count {
            let time = Double(start + 1_024) / Stage.rate
            voice.withUnsafeBufferPointer {
                _ = listener.hearVoice(UnsafeBufferPointer(rebasing: $0[start..<start + 1_024]), sampleRate: Stage.rate, at: time) { $0 }
            }
            start += 1_024
            // Looked at now and then, as a page that comes and goes would.
            if start % (1_024 * 7) == 0 {
                let glimpse = listener.glimpse(past: &mark)
                XCTAssertEqual(glimpse.frames.last, listener.take.frames.last)
                handed += glimpse.frames.count
            }
        }
        handed += listener.glimpse(past: &mark).frames.count
        XCTAssertEqual(handed, listener.take.frames.count, "every frame once")
        XCTAssertTrue(listener.glimpse(past: &mark).frames.isEmpty, "and none twice")
        // A page long away is shown the latest moments, not all it missed.
        var old = NotchKaraokeGlimpse.Mark()
        XCTAssertEqual(listener.glimpse(past: &old).frames.count, NotchKaraokeGlimpse.most)
        XCTAssertEqual(old, listener.heard)
    }
}
