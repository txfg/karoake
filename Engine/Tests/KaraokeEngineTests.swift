// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import XCTest
@testable import KaraokeEngine

final class KaraokeEngineTests: XCTestCase {
    private let english = FeatureStrings.notchKaraoke(.enUS)

    private func describe(_ name: String, _ report: NotchKaraokeReport) {
        let bullets = NotchKaraokeFeedback.bullets(for: report, strings: english)
        print("\(name): score \(report.score.map(String.init) ?? "-") pitch \(report.pitch.map(String.init) ?? "-") "
              + "timing \(report.timing.map(String.init) ?? "-") lines \(report.lines.map(String.init) ?? "-") "
              + "steady \(report.steadiness.map(String.init) ?? "-") tuning \(report.tuning) on \(report.onNotes) "
              + "entry \(report.entry) waver \(report.waver) sung \(report.sungSeconds) song \(report.comparedWithSong)\n  "
              + bullets.joined(separator: "\n  "))
    }

    // MARK: Pitch tracking

    func testTrackerFindsSungPitchesAcrossTheVoice() {
        let tracker = NotchKaraokePitchTracker(sampleRate: 16_000, window: 1_024)
        for frequency in [82.4, 110, 196, 261.6, 440, 659.3, 880] {
            let samples = Stage.tone(frequency, rate: 16_000, count: 1_024)
            let pitch = samples.withUnsafeBufferPointer { tracker.pitch(of: $0) }
            XCTAssertNotNil(pitch, "\(frequency) Hz is found")
            if let pitch {
                XCTAssertLessThan(abs(1_200 * log2(pitch.frequency / frequency)), 12, "\(frequency) Hz is placed within cents")
                XCTAssertGreaterThan(pitch.clarity, 0.85)
            }
        }
    }

    func testTrackerHearsNoNoteInNoise() {
        let tracker = NotchKaraokePitchTracker(sampleRate: 16_000, window: 1_024)
        var dice = Stage.Dice(state: 3)
        var voiced = 0
        for _ in 0..<40 {
            let samples = (0..<1_024).map { _ in Float(dice.unit() - 0.5) }
            if let pitch = samples.withUnsafeBufferPointer({ tracker.pitch(of: $0) }),
               pitch.clarity >= NotchKaraokeSignal.voicedClarity { voiced += 1 }
        }
        XCTAssertLessThanOrEqual(voiced, 1, "noise is not a sung note")
    }

    func testDecimatorKeepsATonesPitchAndLevel() {
        var decimator = NotchKaraokeDecimator(sampleRate: 48_000)
        XCTAssertEqual(decimator.factor, 3)
        XCTAssertEqual(decimator.outputRate, 16_000)
        var output: [Float] = []
        let tone = Stage.tone(440, rate: 48_000, count: 48_000, overtones: [0.5])
        // In uneven buffers, as a microphone delivers them.
        var start = 0
        for size in [1_000, 37, 4_096, 511] + [Int](repeating: 2_048, count: 30) where start < tone.count {
            let end = min(tone.count, start + size)
            tone.withUnsafeBufferPointer { decimator.process(UnsafeBufferPointer(rebasing: $0[start..<end]), into: &output) }
            start = end
        }
        XCTAssertGreaterThan(output.count, 15_000)
        let level = output.withUnsafeBufferPointer { NotchKaraokeSignal.level(of: $0) }
        XCTAssertEqual(Double(level), 0.5 / 2.0.squareRoot(), accuracy: 0.01)
        let tracker = NotchKaraokePitchTracker(sampleRate: 16_000, window: 1_024)
        let pitch = output.withUnsafeBufferPointer { tracker.pitch(of: UnsafeBufferPointer(rebasing: $0[4_000..<5_024])) }
        XCTAssertEqual(pitch?.frequency ?? 0, 440, accuracy: 2)
    }

    // MARK: Reading the song

    func testReferenceNamesTheNotesOfAChord() {
        let reference = NotchKaraokeReference(sampleRate: 16_000)
        // C, E and G, each with overtones, and a hiss under them.
        var dice = Stage.Dice(state: 11)
        var samples = (0..<4_096).map { _ in Float(dice.unit() - 0.5) * 0.02 }
        for note in [60.0, 64, 67] {
            let tone = Stage.tone(Stage.hertz(note), rate: 16_000, count: 4_096)
            for index in samples.indices { samples[index] += tone[index] * 0.6 }
        }
        let chroma = samples.withUnsafeBufferPointer { reference.chroma(of: $0, at: 0) }
        XCTAssertNotNil(chroma)
        guard let chroma else { return }
        for cents in [0.0, 400, 700] {
            XCTAssertGreaterThan(chroma.fit(cents: cents).value, 0.6, "\(cents) cents above C is sounding")
        }
        for cents in [100.0, 300, 600, 1_000] {
            XCTAssertLessThan(chroma.fit(cents: cents).value, 0.35, "\(cents) cents above C is not")
        }
        let flat = chroma.fit(cents: 360)
        XCTAssertLessThan(flat.offset, -20, "a note sung under E is reported flat")
        XCTAssertGreaterThan(flat.offset, -60)
        let silence = [Float](repeating: 0, count: 4_096)
        XCTAssertEqual(silence.withUnsafeBufferPointer { reference.chroma(of: $0, at: 0) }?.notes, [], "silence sounds no note")
    }

    // MARK: Whole performances

    func testASingerOnTheTuneScoresHigh() {
        // An octave under the record, as a low voice sings a high tune, with
        // vibrato, and a breath behind the beat.
        let voice = Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08).map { $0 - 12 } }
        let report = Stage.report(microphone: voice)
        describe("good", report)
        XCTAssertGreaterThanOrEqual(report.score ?? 0, 85)
        XCTAssertGreaterThanOrEqual(report.pitch ?? 0, 85)
        XCTAssertGreaterThanOrEqual(report.timing ?? 0, 90)
        XCTAssertEqual(report.lines, 100)
        XCTAssertEqual(report.linesSung, Stage.lineCount)
        XCTAssertTrue(report.comparedWithSong)
        XCTAssertLessThanOrEqual(abs(report.tuning), 10)
    }

    func testTheSongLeakingIntoTheMicrophoneDoesNotChangeAGoodScore() {
        let voice = Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08) }
        let clean = Stage.report(microphone: voice)
        let leaking = Stage.report(microphone: voice, bleed: 0.15)
        describe("speakers", leaking)
        XCTAssertGreaterThanOrEqual(leaking.score ?? 0, 80)
        XCTAssertLessThanOrEqual(abs((leaking.score ?? 0) - (clean.score ?? 0)), 8)
    }

    func testNobodySingingIsNotScoredEvenWithTheSongInTheRoom() {
        let silent = [Float](repeating: 0, count: Int(Stage.duration * Stage.rate))
        for bleed: Float in [0, 0.15, 0.5] {
            let report = Stage.report(microphone: silent, bleed: bleed)
            describe("silent bleed \(bleed)", report)
            XCTAssertNil(report.score, "the song alone earns no score at bleed \(bleed)")
            XCTAssertEqual(NotchKaraokeFeedback.bullets(for: report, strings: english),
                           [bleed > 0 ? english.feedbackDrowned : english.feedbackTooShort])
        }
    }

    func testASongThatRisesAndFallsIsNotTakenForASinger() {
        let silent = [Float](repeating: 0, count: Int(Stage.duration * Stage.rate))
        let records = [("its singer alone", Stage.record(band: 0, drums: false)),
                       ("chopped chords", Stage.record(staccato: true)),
                       ("a quiet band", Stage.record(band: 0.3, drums: false))]
        for (name, record) in records {
            for bleed: Float in [0.1, 0.3, 1] {
                let report = Stage.report(microphone: silent, song: record, bleed: bleed)
                XCTAssertNil(report.score, "\(name) alone earns no score at bleed \(bleed)")
            }
        }
    }

    func testASingerOverTheSpeakersIsHeardUntilTheSongDrownsThem() {
        let voice = Stage.voice(vibrato: 20) { Stage.note(at: $0 - 0.08) }
        let heard = Stage.report(microphone: voice, bleed: 0.3)
        describe("speakers up", heard)
        XCTAssertGreaterThanOrEqual(heard.score ?? 0, 85)
        let wrong = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 + 1 } }, bleed: 0.3)
        XCTAssertLessThanOrEqual(wrong.score ?? 100, 10, "the speakers do not sing for a singer on the wrong notes")
        let drowned = Stage.report(microphone: voice, bleed: 1)
        describe("speakers loud", drowned)
        XCTAssertNil(drowned.score)
        XCTAssertEqual(NotchKaraokeFeedback.bullets(for: drowned, strings: english), [english.feedbackDrowned])
    }

    func testSingingWithHardlyABreathIsStillHeard() {
        // The tune with no gap between its lines, and a fifth of a second
        // of breath every four.
        let tune: (Double) -> Double? = { time in
            guard time >= 0, time < Stage.duration, time.truncatingRemainder(dividingBy: 4) < 3.8 else { return nil }
            let step = Int(time / Stage.noteLength)
            return Double(Stage.melody[(step / Stage.notesPerLine) % Stage.lineCount][step % Stage.notesPerLine])
        }
        let report = Stage.report(microphone: Stage.voice(vibrato: 20) { tune($0 - 0.08) }, song: Stage.record(tune: tune))
        describe("no breath", report)
        XCTAssertGreaterThanOrEqual(report.score ?? 0, 85)
    }

    func testAFlatSingerIsToldSoInCents() {
        let voice = Stage.voice { Stage.note(at: $0 - 0.08).map { $0 - 0.45 } }
        let report = Stage.report(microphone: voice)
        describe("flat", report)
        XCTAssertLessThan(report.pitch ?? 100, 75)
        XCTAssertLessThanOrEqual(report.tuning, -30)
        XCTAssertGreaterThanOrEqual(report.tuning, -60)
        let bullets = NotchKaraokeFeedback.bullets(for: report, strings: english)
        XCTAssertTrue(bullets.contains { $0.hasPrefix("Pitch: ") && $0.contains("cents flat") }, "\(bullets)")
    }

    func testWrongNotesScoreLow() {
        let semitone = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 + 1 } })
        describe("semitone up", semitone)
        XCTAssertLessThanOrEqual(semitone.pitch ?? 100, 10)
        XCTAssertLessThanOrEqual(semitone.score ?? 100, 10, "being on time does not make up for the wrong notes")

        var dice = Stage.Dice(state: 21)
        let wandering = (0..<200).map { _ in 50 + Double(dice.next() % 20) + dice.unit() }
        let random = Stage.report(microphone: Stage.voice { time in
            Stage.note(at: time - 0.08).map { _ in wandering[Int(time / 0.4) % wandering.count] }
        })
        describe("random", random)
        XCTAssertLessThanOrEqual(random.pitch ?? 100, 30)

        let drone = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { _ in 55 } })
        describe("drone", drone)
        XCTAssertLessThanOrEqual(drone.pitch ?? 100, 20)
        XCTAssertLessThanOrEqual(drone.score ?? 100, 20)
        XCTAssertTrue(NotchKaraokeFeedback.bullets(for: drone, strings: english).contains(english.feedbackOffTune))
    }

    func testASongThatRepeatsItselfDoesNotRewardADrone() {
        // Two notes back and forth over one chord, then a tune over one chord.
        let riff: (Double) -> Double? = { time in Stage.note(at: time).map { _ in Int(time / 0.4) % 2 == 0 ? 64 : 67 } }
        let vamp = [[48, 60, 64, 67]]
        let riffing = Stage.record(chords: vamp, tune: riff)
        let onIt = Stage.report(microphone: Stage.voice(vibrato: 20) { riff($0 - 0.08) }, song: riffing)
        let humming = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { _ in 64 } }, song: riffing)
        describe("riff", onIt)
        describe("riff hummed", humming)
        XCTAssertGreaterThanOrEqual(onIt.score ?? 0, 90)
        XCTAssertLessThanOrEqual(humming.score ?? 100, 60)

        let oneChord = Stage.record(chords: vamp)
        let tune = Stage.report(microphone: Stage.voice(vibrato: 20) { Stage.note(at: $0 - 0.08) }, song: oneChord)
        let root = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { _ in 60 } }, song: oneChord)
        describe("one chord", tune)
        describe("one chord hummed", root)
        XCTAssertGreaterThanOrEqual(tune.score ?? 0, 90)
        XCTAssertLessThanOrEqual(root.score ?? 100, 15)
    }

    func testTheSongStaysTheJudgeWhenOnlyPartOfItWasRead() {
        var record = Stage.song
        for index in (record.count * 45 / 100)..<record.count { record[index] = 0 }
        let report = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 + 1 } }, song: record)
        describe("half read", report)
        XCTAssertTrue(report.comparedWithSong)
        XCTAssertLessThanOrEqual(report.pitch ?? 100, 10)
    }

    func testRemarksAgreeWithTheMarks() {
        func bullets(_ report: NotchKaraokeReport) -> [String] { NotchKaraokeFeedback.bullets(for: report, strings: english) }
        // Inside what the pitch forgives, so nothing to aim for.
        let slightlyFlat = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 - 0.15 } })
        XCTAssertGreaterThanOrEqual(slightlyFlat.pitch ?? 0, 90)
        XCTAssertFalse(bullets(slightlyFlat).contains { $0.contains("cents") }, "\(bullets(slightlyFlat))")
        // Nearer the next note down than its own: off the notes, not sharp of them.
        let farFlat = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 - 0.75 } })
        XCTAssertTrue(bullets(farFlat).contains { $0.hasSuffix("of notes off target") }, "\(bullets(farFlat))")
        XCTAssertFalse(bullets(farFlat).contains { $0.contains("Weakest") || $0.contains("Best") })
        // As late as wireless headphones can make a singer, and forgiven.
        let forgiven = Stage.report(microphone: Stage.voice(vibrato: 20) { Stage.note(at: $0 - 0.45) })
        XCTAssertGreaterThanOrEqual(forgiven.timing ?? 0, 95)
        XCTAssertTrue(bullets(forgiven).contains(english.feedbackOnTime), "\(bullets(forgiven))")
    }

    func testAWideVibratoIsOnItsNote() {
        let report = Stage.report(microphone: Stage.voice(vibrato: 80) { Stage.note(at: $0 - 0.08) })
        describe("wide vibrato", report)
        XCTAssertGreaterThanOrEqual(report.pitch ?? 0, 85)
    }

    func testALateSingerLosesTimingAndIsToldByHowMuch() {
        let voice = Stage.voice(vibrato: 20) { Stage.note(at: $0 - 0.7) }
        let report = Stage.report(microphone: voice)
        describe("late", report)
        XCTAssertLessThanOrEqual(report.timing ?? 100, 80)
        XCTAssertGreaterThanOrEqual(report.entry, 600)
        XCTAssertLessThanOrEqual(report.entry, 800)
        let bullets = NotchKaraokeFeedback.bullets(for: report, strings: english)
        XCTAssertTrue(bullets.contains { $0.hasPrefix("Timing: entries") && $0.hasSuffix("ms late") }, "\(bullets)")
    }

    func testWirelessHeadphonesAreNotBlamedOnTheSinger() {
        // Everything a quarter of a second behind: the headphones, not the singer.
        let report = Stage.report(microphone: Stage.voice(vibrato: 20) { Stage.note(at: $0 - 0.25) })
        describe("wireless", report)
        XCTAssertGreaterThanOrEqual(report.timing ?? 0, 90)
        XCTAssertGreaterThanOrEqual(report.pitch ?? 0, 80)
        XCTAssertTrue(NotchKaraokeFeedback.bullets(for: report, strings: english).contains(english.feedbackOnTime))
    }

    func testSkippedLinesAreCounted() {
        let voice = Stage.voice(vibrato: 20) { time in
            Int(time / Stage.lineLength) % 2 == 0 ? Stage.note(at: time - 0.08) : nil
        }
        let report = Stage.report(microphone: voice)
        describe("half", report)
        XCTAssertEqual(report.lineCount, Stage.lineCount)
        XCTAssertEqual(report.linesSung, Stage.lineCount / 2)
        XCTAssertEqual(report.lines, 50)
        XCTAssertGreaterThanOrEqual(report.pitch ?? 0, 80, "the lines that were sung were sung well")
        XCTAssertLessThanOrEqual(report.score ?? 100, 70, "and half a song is not a whole one")
        XCTAssertGreaterThanOrEqual(report.score ?? 0, 50)
        let bullets = NotchKaraokeFeedback.bullets(for: report, strings: english)
        XCTAssertTrue(bullets.contains("Lines sung: 5 of 10"), "\(bullets)")

        let opening = Stage.report(microphone: Stage.voice(vibrato: 20) { time in
            Int(time / Stage.lineLength) < 3 ? Stage.note(at: time - 0.08) : nil
        })
        describe("three lines", opening)
        XCTAssertLessThanOrEqual(opening.score ?? 100, 55)
    }

    func testAWaveringVoiceLosesSteadiness() {
        // Long notes, so there is something to hold.
        func held(_ drift: Double) -> [Float] {
            Stage.voice { time in
                Stage.note(at: time).map { _ in
                    let line = Int(time / Stage.lineLength)
                    let within = time - Double(line) * Stage.lineLength
                    return Double(Stage.melody[line][Int(within / 1.6) % Stage.notesPerLine])
                        + drift * sin(2 * Double.pi * 0.9 * time) / 100
                }
            }
        }
        let steady = Stage.report(microphone: held(0))
        let wavering = Stage.report(microphone: held(40))
        describe("steady", steady)
        describe("wavering", wavering)
        XCTAssertGreaterThanOrEqual(steady.steadiness ?? 0, 90)
        XCTAssertLessThanOrEqual(wavering.steadiness ?? 100, 50)
        XCTAssertGreaterThanOrEqual(wavering.waver, 20)
    }

    func testVibratoIsNotWavering() {
        let report = Stage.report(microphone: Stage.voice(vibrato: 40) { time in
            Stage.note(at: time).map { _ in Double(Stage.melody[Int(time / Stage.lineLength)][0]) }
        })
        describe("vibrato", report)
        XCTAssertGreaterThanOrEqual(report.steadiness ?? 0, 70)
    }

    func testWithoutTheSongNotesAreHeldAgainstTheScale() {
        let good = Stage.report(microphone: Stage.voice(vibrato: 15) { Stage.note(at: $0 - 0.08) }, song: nil)
        describe("scale good", good)
        XCTAssertFalse(good.comparedWithSong)
        XCTAssertGreaterThanOrEqual(good.pitch ?? 0, 80)
        let between = Stage.report(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 + 0.45 } }, song: nil)
        describe("scale between", between)
        XCTAssertLessThanOrEqual(between.pitch ?? 100, 25)
        let bullets = NotchKaraokeFeedback.bullets(for: good, strings: english)
        XCTAssertTrue(bullets.contains(english.feedbackScaleOnly), "\(bullets)")
    }

    func testAPausedSongKeepsNoFrames() {
        let listener = NotchKaraokeListener(microphoneRate: 48_000)
        let voice = Stage.voice(duration: 1) { _ in 60 }
        voice.withUnsafeBufferPointer { _ = listener.hearVoice($0, sampleRate: 48_000, at: 1) { _ in nil } }
        XCTAssertTrue(listener.take.frames.isEmpty)
        voice.withUnsafeBufferPointer { _ = listener.hearVoice($0, sampleRate: 48_000, at: 2) { $0 } }
        XCTAssertFalse(listener.take.frames.isEmpty)
    }

    func testAMicrophoneThatChangesRateKeepsItsPitch() {
        let listener = NotchKaraokeListener(microphoneRate: 48_000)
        for rate in [48_000.0, 16_000, 44_100, 24_000] {
            let samples = Stage.tone(220, rate: rate, count: Int(rate), overtones: [0.2])
            let frame = samples.withUnsafeBufferPointer { listener.hearVoice($0, sampleRate: rate, at: 1) { $0 } }
            XCTAssertEqual(Double(frame?.note ?? 0), 57, accuracy: 0.15, "A3 at \(rate) Hz")
        }
    }

    // MARK: Feedback

    func testTheLeadRemarkNeverReadsAgainstThePitchBesideIt() {
        // Notes landing on the song's harmony: most of them land, and the
        // pitch is still low. The remark says why, not "on target".
        var report = NotchKaraokeReport()
        report.score = 32
        report.pitch = 32
        report.steadiness = 100
        report.comparedWithSong = true
        report.onNotes = 69
        report.followsTune = 60
        report.drowned = 40
        XCTAssertEqual(NotchKaraokeFeedback.bullets(for: report, strings: english), [
            "Pitch: notes do not follow the melody",
            "Song louder than the voice at the microphone: use headphones",
            "Held notes: steady",
        ])
        report.pitch = 64
        XCTAssertEqual(NotchKaraokeFeedback.bullets(for: report, strings: english).first, "Pitch: 69% of notes on target")
    }

    func testFeedbackIsShortSpecificAndStable() {
        var report = NotchKaraokeReport()
        report.score = 61
        report.pitch = 58
        report.timing = 70
        report.lines = 73
        report.steadiness = 45
        report.comparedWithSong = true
        report.tuning = -30
        report.onNotes = 55
        report.entry = 400
        report.linesSung = 16
        report.lineCount = 22
        report.waver = 35
        report.weakest = .init(start: 102.4, text: "And the words went on and on past the edge of it all", score: 34)
        report.best = .init(start: 12, text: "First line", score: 91)
        let bullets = NotchKaraokeFeedback.bullets(for: report, strings: english)
        XCTAssertEqual(bullets, [
            "Pitch: 30 cents flat, aim higher",
            "Timing: entries 400 ms late",
            "Weakest: 1:42 “And the words went on and…” (34%)",
            "Held notes: wavering by 35 cents",
        ])
        XCTAssertEqual(NotchKaraokeFeedback.bullets(for: report, strings: english), bullets)
        XCTAssertEqual(NotchKaraokeFeedback.bullets(for: report, strings: english, limit: 2).count, 2)
        for language in AppLanguage.allCases {
            let lines = NotchKaraokeFeedback.bullets(for: report, strings: FeatureStrings.notchKaraoke(language), limit: 8)
            XCTAssertEqual(lines.count, 6, language.rawValue)
            for line in lines {
                XCTAssertLessThanOrEqual(line.count, 64, "\(language.rawValue): \(line)")
                XCTAssertFalse(line.contains("%d") || line.contains("%@"), "\(language.rawValue) fills every blank: \(line)")
            }
        }
    }

    func testEveryLanguageHasEveryString() {
        let formats: [String: [String]] = [
            "feedbackFlat": ["%d"], "feedbackSharp": ["%d"], "feedbackOnNotes": ["%d"], "feedbackOffNotes": ["%d"],
            "feedbackLate": ["%d"], "feedbackEarly": ["%d"], "feedbackLines": ["%d", "%d"],
            "feedbackWeakest": ["%@", "%@", "%d"], "feedbackBest": ["%@", "%@", "%d"], "feedbackWaver": ["%d"],
        ]
        for language in AppLanguage.allCases {
            let children = Mirror(reflecting: FeatureStrings.notchKaraoke(language)).children
            XCTAssertEqual(children.count, 39)
            for child in children {
                guard let value = child.value as? String, let label = child.label else { return XCTFail("a string") }
                XCTAssertFalse(value.isEmpty || value.contains("—"), "\(language.rawValue).\(label)")
                // The same placeholders, in the same order, in every language.
                let found = value.replacingOccurrences(of: "%%", with: "").components(separatedBy: "%").dropFirst().map { "%" + $0.prefix(1) }
                XCTAssertEqual(found, formats[label] ?? [], "\(language.rawValue).\(label)")
            }
        }
    }

    func testReportTravelsAsJSON() throws {
        var report = NotchKaraokeReport()
        report.score = 80
        report.weakest = .init(start: 3, text: "a", score: 40)
        let data = try JSONEncoder().encode(report)
        XCTAssertEqual(try JSONDecoder().decode(NotchKaraokeReport.self, from: data), report)
    }

    // MARK: Cost

    func testListeningCostsAFractionOfACore() {
        let voice = Stage.voice(duration: 20, vibrato: 20) { Stage.note(at: $0) }
        let started = Date()
        _ = Stage.perform(microphone: voice)
        let spent = Date().timeIntervalSince(started)
        print("listening to 20 s took \(spent) s")
        // Unoptimised, in a test. The app's build is several times faster.
        XCTAssertLessThan(spent, 20 * 0.5)
    }
}
