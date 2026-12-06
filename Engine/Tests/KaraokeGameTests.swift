// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import XCTest
@testable import KaraokeEngine

/// The arcade side of a take: what is counted as it is sung, and what goes
/// off for it at the end.
final class KaraokeGameTests: XCTestCase {
    /// Plays a finished take through as the recorder plays a running one.
    private func play(_ take: NotchKaraokeTake) -> NotchKaraokeTally {
        var play = NotchKaraokePlay()
        var frame = 0
        var reading = 0
        var time = 0.0
        var before = 0
        let end = max(take.frames.last?.time ?? 0, take.song.last?.time ?? 0)
        while time <= end + NotchKaraokeTrace.reading {
            var glimpse = NotchKaraokeGlimpse()
            while frame < take.frames.count, take.frames[frame].time <= time { glimpse.frames.append(take.frames[frame]); frame += 1 }
            while reading < take.song.count, take.song[reading].time <= time { glimpse.song.append(take.song[reading]); reading += 1 }
            play.hear(glimpse)
            XCTAssertGreaterThanOrEqual(play.tally.points, before, "points are never taken back")
            before = play.tally.points
            time += NotchKaraokeTrace.reading
        }
        return play.end()
    }

    func testSingingTheTuneBuildsACombo() {
        let tally = play(Stage.perform(microphone: Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08).map { $0 - 12 } }))
        XCTAssertGreaterThan(tally.judged, 30, "about two calls a second of singing")
        XCTAssertGreaterThan(tally.count(of: .perfect) + tally.count(of: .great), tally.judged * 3 / 4)
        XCTAssertLessThan(tally.count(of: .miss), tally.judged / 8)
        XCTAssertGreaterThanOrEqual(tally.longest, 15, "long enough to triple what a call is worth")
        XCTAssertGreaterThan(tally.points, tally.judged * 100, "and so worth more than its calls alone")
        XCTAssertTrue(tally.landed)
        XCTAssertEqual(tally.hits.reduce(0, +), tally.judged)
    }

    func testSingingOffTheTuneBuildsNothing() {
        let off = play(Stage.perform(microphone: Stage.voice { Stage.note(at: $0 - 0.08).map { $0 - 12.5 } }))
        XCTAssertGreaterThan(off.judged, 30)
        XCTAssertGreaterThan(off.count(of: .miss), off.judged * 3 / 4)
        XCTAssertLessThan(off.longest, 5, "never long enough to be worth double")
        let on = play(Stage.perform(microphone: Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08).map { $0 - 12 } }))
        XCTAssertLessThan(off.points * 8, on.points, "\(off.points) against \(on.points)")
    }

    func testNobodySingingCountsNothing() {
        let silent = [Float](repeating: 0, count: Int(Stage.duration * Stage.rate))
        for bleed: Float in [0, 0.5] {
            let tally = play(Stage.perform(microphone: silent, bleed: bleed))
            XCTAssertLessThanOrEqual(tally.judged, 3, "the song from the speakers is nobody's take")
            XCTAssertLessThan(tally.points, 400)
            XCTAssertEqual(tally.total(score: nil), 0, "and a take with no score has no points")
            XCTAssertFalse(tally.landed, "nor does it bring out a song's words")
        }
    }

    func testOnlyTheSongsOwnNotesSayAVoiceIsSingingAlong() {
        // With the song unheard the scale stands in for it: points may be
        // counted, and nothing says that anybody is singing along.
        let alone = play(Stage.perform(microphone: Stage.voice(vibrato: 25) { Stage.note(at: $0 - 0.08).map { $0 - 12 } },
                                       song: nil))
        XCTAssertGreaterThan(alone.judged, 30)
        XCTAssertEqual(alone.followed, 0)
        XCTAssertFalse(alone.landed)
        // A second stretch on the song's notes is what says so.
        var judge = NotchKaraokeJudge()
        func held(sure: Bool) -> [NotchKaraokeTrace.Point] {
            (0..<NotchKaraokeJudge.stretch).map {
                NotchKaraokeTrace.Point(time: Double($0) / 30, note: 60, lean: 4, on: true, sure: sure)
            }
        }
        judge.hear(held(sure: true))
        XCTAssertFalse(judge.tally.landed)
        judge.hear(held(sure: false))
        XCTAssertFalse(judge.tally.landed)
        judge.hear(held(sure: true))
        XCTAssertTrue(judge.tally.landed)
        XCTAssertEqual(judge.tally.combo, 3)
    }

    func testACallAtATime() {
        func points(_ count: Int, lean: Float, from start: Double = 0, note: Float = 60) -> [NotchKaraokeTrace.Point] {
            (0..<count).map { .init(time: start + Double($0) * 0.032, note: note, lean: lean, on: abs(lean) <= NotchKaraokeTrace.near) }
        }
        var judge = NotchKaraokeJudge()
        judge.hear(points(NotchKaraokeJudge.stretch - 1, lean: 5))
        XCTAssertEqual(judge.tally.judged, 0, "a stretch is judged when it is whole")
        judge.hear(points(1, lean: 5, from: 0.48))
        XCTAssertEqual(judge.tally.last, .perfect)
        XCTAssertEqual(judge.tally.points, 100)
        // A note that ends early is judged on what there was of it, and a scrap is not judged at all.
        judge.hear(points(NotchKaraokeJudge.least, lean: 30, from: 1))
        judge.hear(points(3, lean: 80, from: 2))
        judge.hear(points(NotchKaraokeJudge.stretch, lean: 80, from: 3, note: 64))
        XCTAssertEqual(judge.tally.judged, 3)
        XCTAssertEqual(judge.tally.count(of: .great), 1)
        XCTAssertEqual(judge.tally.last, .miss)
        XCTAssertEqual(judge.tally.combo, 0, "a miss ends the combo")
        XCTAssertEqual(judge.tally.longest, 2)
        XCTAssertEqual(judge.tally.points, 170)
        // Half on the note is good, and a combo of five doubles what lands.
        var long = NotchKaraokeJudge()
        for index in 0..<5 { long.hear(points(NotchKaraokeJudge.stretch, lean: 5, from: Double(index))) }
        XCTAssertEqual(long.tally.points, 400 + 200, "the fifth in a row is worth double")
        XCTAssertEqual(long.tally.multiplier, 2)
        let mixed = points(8, lean: 5, from: 10) + points(8, lean: 60, from: 10.256)
        long.hear(mixed)
        XCTAssertEqual(long.tally.last, .good)
        long.hear(points(NotchKaraokeJudge.least - 1, lean: 5, from: 20))
        long.rest()
        XCTAssertEqual(long.tally.judged, 6, "what is left at the end is too short to call")
        XCTAssertEqual([0, 4, 5, 14, 15, 29, 30, 400].map(NotchKaraokeTally.multiplier(at:)), [1, 1, 2, 2, 3, 3, 4, 4])
    }

    func testTheScoreDecidesWhatThePointsAreWorth() {
        var judge = NotchKaraokeJudge()
        judge.hear((0..<160).map { .init(time: Double($0) * 0.032, note: 60, lean: 0, on: true) })
        let tally = judge.tally
        XCTAssertEqual(tally.total(score: nil), 0)
        XCTAssertEqual(tally.total(score: 0), tally.points)
        XCTAssertEqual(tally.total(score: 100), tally.points * 2)
        XCTAssertEqual(tally.total(score: 50) % 10, 0)
        XCTAssertGreaterThan(tally.total(score: 80), tally.total(score: 20))
        XCTAssertEqual([0, 39, 40, 59, 60, 74, 75, 89, 90, 100].map(NotchKaraokeTally.stars(for:)), [1, 1, 2, 2, 3, 3, 4, 4, 5, 5])
        let data = try? JSONEncoder().encode(tally)
        XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(NotchKaraokeTally.self, from: $0) }, tally)
    }

    func testABestTakeIsOnlyBeatenByMore() {
        XCTAssertFalse(NotchKaraokeBest.isBeaten(nil, by: 0), "a take with no points is nobody's best")
        XCTAssertTrue(NotchKaraokeBest.isBeaten(nil, by: 10))
        let best = NotchKaraokeBest(points: 5_000, score: 82, title: "Paper Lanterns", artist: "The Example Band",
                                    date: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertFalse(NotchKaraokeBest.isBeaten(best, by: 5_000), "a tie leaves the first")
        XCTAssertTrue(NotchKaraokeBest.isBeaten(best, by: 5_010))
        XCTAssertEqual(best.stars, 4)
        let data = try? JSONEncoder().encode(best)
        XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(NotchKaraokeBest.self, from: $0) }, best)
    }

    func testAShowIsItsTakesOwnWithMoreActsTheBetterTheTake() {
        var seen = Set<NotchKaraokeShow.Act>()
        var sides = Set<NotchKaraokeShow.Side>()
        for stars in 1...5 {
            for seed in UInt64(0)..<60 {
                let show = NotchKaraokeShow(stars: stars, seed: seed)
                XCTAssertEqual(show, NotchKaraokeShow(stars: stars, seed: seed), "the same each time it is drawn")
                XCTAssertEqual(show.acts.count, [1, 1, 2, 2, 3][stars - 1])
                XCTAssertEqual(Set(show.acts).count, show.acts.count, "no act twice")
                XCTAssertEqual(show.firework != nil, show.acts.contains(.fireworks))
                XCTAssertEqual(show.floor != nil, show.acts.contains(.floor))
                XCTAssertEqual(!show.outlines.isEmpty, show.acts.contains(.stars))
                XCTAssertEqual(!show.beams.isEmpty, show.acts.contains(.lights))
                XCTAssertEqual(!show.streaks.isEmpty, show.acts.contains(.streaks))
                XCTAssertEqual(!show.confetti.isEmpty, show.acts.contains(.confetti))
                XCTAssertGreaterThan(show.duration, 0.5)
                XCTAssertLessThan(show.duration, 4, "over before the next song's first line")
                seen.formUnion(show.acts)
                sides.insert(show.side)
            }
        }
        XCTAssertEqual(seen.count, NotchKaraokeShow.Act.allCases.count, "every act has its takes")
        XCTAssertEqual(sides.count, 3)
        XCTAssertNotEqual(NotchKaraokeShow(stars: 5, seed: 1), NotchKaraokeShow(stars: 5, seed: 2))
    }

    func testAShowStaysInItsWindowAndGoesOut() {
        // The stage's window leaves about this much beside the points where
        // the island is at its widest, and under them. Above them is the
        // top of the screen, which cuts off nothing that matters.
        let beside = 300.0, under = 290.0
        for stars in 1...5 {
            for seed in UInt64(0)..<40 {
                let show = NotchKaraokeShow(stars: stars, seed: seed)
                let moments = stride(from: 0.0, through: show.duration, by: 0.05)
                let after = show.duration + 0.01
                for outline in show.outlines {
                    XCTAssertNil(show.place(of: outline, at: outline.at - 0.01))
                    XCTAssertNil(show.place(of: outline, at: after))
                    for time in moments {
                        guard let place = show.place(of: outline, at: time) else { continue }
                        XCTAssertLessThan(abs(place.x) + place.size, beside)
                        XCTAssertLessThan(place.y + place.size, under)
                        XCTAssertTrue((0...1).contains(place.glow))
                    }
                }
                for beam in show.beams {
                    XCTAssertTrue((1...3).contains(abs(beam.slot)))
                    XCTAssertLessThanOrEqual(beam.length, under)
                    XCTAssertNil(show.aim(of: beam, at: after))
                    for time in moments {
                        guard let aim = show.aim(of: beam, at: time) else { continue }
                        XCTAssertLessThan(abs(aim.angle), 0.9, "a lamp points down, not along the menu bar")
                        XCTAssertTrue((0...1).contains(aim.glow))
                    }
                }
                for streak in show.streaks {
                    XCTAssertNil(show.place(of: streak, at: after))
                    for time in moments {
                        guard let place = show.place(of: streak, at: time) else { continue }
                        XCTAssertLessThanOrEqual(place.near, place.far)
                        XCTAssertGreaterThanOrEqual(place.near, streak.from - 0.001, "it starts clear of the points")
                        XCTAssertLessThan(place.far + 12, beside)
                        XCTAssertTrue((0...1).contains(place.glow))
                    }
                }
                if let floor = show.floor {
                    XCTAssertNil(show.light(of: floor, column: 0, row: 0, at: after))
                    var brightest = 0.0
                    for time in moments {
                        for row in 0..<floor.rows {
                            for column in 0..<floor.columns {
                                guard let light = show.light(of: floor, column: column, row: row, at: time) else { continue }
                                XCTAssertLessThan(abs(light.x) + light.size, beside)
                                XCTAssertLessThan(light.y + light.size, under)
                                XCTAssertGreaterThan(light.y, 44, "under the points, not behind them")
                                XCTAssertTrue((0...1).contains(light.glow) && (0..<1).contains(light.hue))
                                brightest = max(brightest, light.glow)
                            }
                        }
                    }
                    XCTAssertGreaterThan(brightest, 0.8, "a wave crosses it")
                }
                for piece in show.confetti {
                    XCTAssertNil(show.place(of: piece, at: after))
                    for time in moments {
                        guard let place = show.place(of: piece, at: time) else { continue }
                        XCTAssertLessThan(abs(place.x) + 10, beside)
                        XCTAssertLessThan(place.y + 10, under)
                        XCTAssertTrue((-1...1).contains(place.face) && (0...1).contains(place.glow))
                    }
                }
            }
        }
    }

    func testAFireworkIsItsTakesOwnAndGrowsWithItsStars() {
        var sizes: [Int] = []
        for stars in 1...5 {
            let firework = NotchKaraokeFirework(stars: stars, seed: 42)
            XCTAssertEqual(firework, NotchKaraokeFirework(stars: stars, seed: 42), "the same plan for the same take")
            XCTAssertNotEqual(firework.sparks, NotchKaraokeFirework(stars: stars, seed: 43).sparks, "and another for another")
            XCTAssertEqual(firework.stars, stars)
            XCTAssertFalse(firework.bursts.isEmpty)
            XCTAssertLessThan(firework.duration, 4, "over before the next song's first line")
            XCTAssertGreaterThan(firework.duration, 0.5)
            sizes.append(firework.sparks.count)
            // Every spark is out for a while, stays near the island, and is gone by the end.
            for spark in firework.sparks {
                XCTAssertTrue(firework.bursts.indices.contains(spark.burst))
                let born = firework.bursts[spark.burst].at + spark.delay
                XCTAssertNil(firework.place(of: spark, at: born - 0.01))
                XCTAssertNil(firework.place(of: spark, at: firework.duration + 0.01))
                for step in 0..<12 {
                    guard let place = firework.place(of: spark, at: born + spark.life * (Double(step) + 0.5) / 12) else { return XCTFail("out") }
                    // The stage's window leaves this much beside the points
                    // where the island is at its widest, and more under them.
                    XCTAssertLessThan(abs(place.x), 300)
                    XCTAssertLessThan(abs(place.y), 250)
                    XCTAssertTrue((0...1).contains(place.glow))
                }
            }
            for burst in firework.bursts {
                XCTAssertNil(firework.ring(of: burst, at: burst.at - 0.01))
                XCTAssertEqual(firework.ring(of: burst, at: burst.at + 0.1) != nil, burst.ring)
                XCTAssertNotNil(firework.flash(of: burst, at: burst.at + 0.05), "each goes off with a flash")
                XCTAssertNil(firework.flash(of: burst, at: burst.at + 0.3), "that is over at once")
            }
            XCTAssertEqual(firework.bursts.contains(where: \.ring), stars >= 4)
        }
        XCTAssertEqual(sizes, sizes.sorted(), "more goes off for a better take")
        XCTAssertGreaterThan(sizes[4], sizes[0] * 10)
        XCTAssertEqual(NotchKaraokeFirework(stars: 9, seed: 1).stars, 5)
        XCTAssertEqual(NotchKaraokeFirework(stars: 0, seed: 1).stars, 1)
        // Over many takes it comes out of every side.
        XCTAssertEqual(Set((0..<60).map { NotchKaraokeFirework(stars: 3, seed: UInt64($0)).side }).count, 3)
    }
}
