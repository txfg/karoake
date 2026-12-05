// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import XCTest
@testable import KaraokeEngine

/// What karaoke decides around a take: when it may run, which song it is of,
/// when that song is over, and which words go with it.
final class KaraokeSupportTests: XCTestCase {
    private func playback(_ title: String? = "Song", playing: Bool = true, elapsed: Double = 0, duration: Double = 200,
                          rate: Double = 1, sampledAt: Date = Date(timeIntervalSinceReferenceDate: 1_000),
                          player: Int32? = 42, hasPosition: Bool = true) -> NotchPlayback {
        NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: "Artist", appPID: player), isPlaying: playing,
                      elapsed: elapsed, duration: duration, rate: rate, sampledAt: sampledAt, hasPosition: hasPosition)
    }

    func testKaraokeRunsOnlyWhenChosenWithTheIslandAndItsMusic() throws {
        let domain = "com.vorssaint.tests.notch-karaoke.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        XCTAssertFalse(NotchKaraokeSupport.isEnabled(in: defaults), "nothing chosen")
        defaults.set(true, forKey: AppFeature.notch.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(true, forKey: AppFeature.notchKaraoke.availabilityKey)
        XCTAssertFalse(NotchKaraokeSupport.isEnabled(in: defaults), "installed and still switched off")
        defaults.set(true, forKey: DefaultsKey.notchKaraokeEnabled)
        XCTAssertTrue(NotchKaraokeSupport.isEnabled(in: defaults))
        defaults.set("music", forKey: DefaultsKey.notchHiddenModules)
        XCTAssertFalse(NotchKaraokeSupport.isEnabled(in: defaults), "the music page is hidden")
        defaults.removeObject(forKey: DefaultsKey.notchHiddenModules)
        defaults.set(false, forKey: DefaultsKey.notchEnabled)
        XCTAssertFalse(NotchKaraokeSupport.isEnabled(in: defaults), "the island is off")
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(false, forKey: AppFeature.notchKaraoke.availabilityKey)
        XCTAssertFalse(NotchKaraokeSupport.isEnabled(in: defaults), "uninstalled with its switch left on")
    }

    func testATakeEndsWithItsSongAndNotBefore() {
        let song = NotchKaraokeSupport.song(of: playback(" Song "))
        XCTAssertEqual(song, NotchKaraokeSupport.Song(title: "Song", player: 42), "a name is read without its padding")
        XCTAssertTrue(NotchKaraokeSupport.isOver(nil, song: song, position: 50), "nothing plays any more")
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback("Next"), song: song, position: 50), "another song")
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback(player: 7), song: song, position: 50), "another player")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(""), song: song, position: 50), "a name yet to be said again")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback("Song - Site"), song: song, position: 50),
                       "a browser adding its site's name")
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback("Son of a Gun"), song: song, position: 50),
                      "a name that only starts alike")
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback("Song (Live)", duration: 260), song: song, position: 50, duration: 200),
                      "another recording of it, told by its length")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback("Song - Site", duration: 201), song: song, position: 50, duration: 200),
                       "the same recording under a longer name")
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback(elapsed: 0.5, duration: 260), song: song, position: 199, duration: 200),
                      "a longer song of the same name starting as this one ends")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(playing: false, elapsed: 199.5), song: song, position: nil),
                       "a take begun on a stopped song waits for it to play")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(playing: false, elapsed: 50), song: song, position: 50), "a pause")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(elapsed: 120), song: song, position: 50), "a seek forward")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(elapsed: 1), song: song, position: 50), "a seek to the start")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(elapsed: 51, duration: 214), song: song, position: 50),
                       "a corrected length")
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback(playing: false, elapsed: 199.5), song: song, position: 199),
                      "stopped at its end")
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback(elapsed: 0.5), song: song, position: 199), "started over on repeat")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(elapsed: 199), song: song, position: 198), "its last seconds")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(elapsed: 0.5, duration: 0), song: song, position: 199),
                       "a stream without a length never ends by the clock")
        XCTAssertFalse(NotchKaraokeSupport.isOver(playback(elapsed: 0.5), song: song, position: nil),
                       "a take that never heard a position")
    }

    func testATakeKeepsItsOwnSongsLength() {
        let song = NotchKaraokeSupport.Song(title: "Song", player: 42)
        let length = NotchKaraokeSupport.length
        XCTAssertEqual(length(0, playback(elapsed: 5), song, nil), 200, "the first length a player says")
        XCTAssertEqual(length(200, playback(elapsed: 51, duration: 214), song, 50), 214, "a late correction")
        XCTAssertEqual(length(200, playback(elapsed: 51, duration: 0), song, 50), 200, "a reading without one")
        XCTAssertEqual(length(200, playback(elapsed: 0.5, duration: 260), song, 50), 200,
                       "the next recording's, come ahead of its name")
        XCTAssertEqual(length(200, playback("Song (Live)", elapsed: 51, duration: 260), song, 50), 200, "another name's")
        // Which is how the next recording is then told from this one.
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback("Song (Live)", elapsed: 1, duration: 260), song: song,
                                                 position: 0.5, duration: 200))
        XCTAssertTrue(NotchKaraokeSupport.isOver(playback(playing: false, elapsed: 199.5), song: song, position: 100,
                                                 duration: 200), "paused, then left at its end")
    }

    func testOnlyReadingsThatFailInARowAreCounted() {
        let failures = NotchKaraokeSupport.failures
        XCTAssertEqual(failures(1, .unavailable, 0.2, true), 2, "a reading that would not start")
        XCTAssertEqual(failures(1, .silent, 8, true), 2, "silence while the song played is a refusal")
        XCTAssertEqual(failures(1, .silent, 8, false), 1, "a paused song is silent whoever listens")
        XCTAssertEqual(failures(3, .moved, 2, true), 3, "a browser moving its sound failed nothing")
        XCTAssertEqual(failures(3, .unavailable, 95, true), 1, "one that heard the song starts the count over")
        XCTAssertEqual(failures(3, .moved, 95, true), 0)
        XCTAssertLessThan(NotchKaraokeSupport.readSettled, NotchKaraokeSupport.pauseLimit)
    }

    func testTheClockFollowsThePlayerOnTheSystemsUptime() throws {
        let read = Date(timeIntervalSinceReferenceDate: 1_000)
        let now = read.addingTimeInterval(2)
        let clock = NotchKaraokeSupport.clock(for: playback(elapsed: 30, sampledAt: read), now: now, uptime: 500)
        XCTAssertEqual(clock.readAt, 498, accuracy: 1e-9, "a reading two seconds old was taken two seconds ago")
        XCTAssertEqual(try XCTUnwrap(clock.position(at: 500)), 32, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(clock.position(at: 510)), 42, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(clock.position(at: 490)), 30, accuracy: 1e-9, "never before its own reading")
        XCTAssertEqual(try XCTUnwrap(clock.position(at: 5_000)), 200, accuracy: 1e-9, "never past the song's end")
        let fast = NotchKaraokeSupport.clock(for: playback(elapsed: 30, rate: 1.5, sampledAt: read), now: read, uptime: 500)
        XCTAssertEqual(try XCTUnwrap(fast.position(at: 510)), 45, accuracy: 1e-9, "a faster song moves faster")
        let endless = NotchKaraokeSupport.clock(for: playback(elapsed: 30, duration: 0, sampledAt: read), now: read, uptime: 500)
        XCTAssertEqual(try XCTUnwrap(endless.position(at: 5_000)), 4_530, accuracy: 1e-9, "a stream has no end to stop at")
        XCTAssertNil(NotchKaraokeSupport.clock(for: playback(playing: false, elapsed: 30), now: read, uptime: 500)
            .position(at: 510), "a paused song is nowhere to sing at")
        XCTAssertNil(NotchKaraokeSupport.clock(for: playback(elapsed: 30, hasPosition: false), now: read, uptime: 500)
            .position(at: 510), "a player that tells no position")
        XCTAssertNil(NotchKaraokeClock(elapsed: .nan, rate: 1, duration: 10, readAt: 0, playing: true).position(at: 1))
        XCTAssertNil(NotchKaraokeClock().position(at: 1), "no reading yet")
    }

    func testSungLinesComeFromTimedLyrics() {
        let lyrics = NotchLyrics(lines: [NotchLyricLine(time: 10, text: "first"), NotchLyricLine(time: 14, text: " "),
                                         NotchLyricLine(time: 20, text: "second"), NotchLyricLine(time: 50, text: "last")],
                                 plain: "", instrumental: false)
        let lines = NotchKaraokeSupport.lines(from: lyrics, offset: 0, duration: 55)
        XCTAssertEqual(lines.map(\.text), ["first", "second", "last"], "a wordless line is a break, not a line")
        XCTAssertEqual(lines.map(\.start), [10, 20, 50])
        XCTAssertEqual(lines.map(\.end), [14, 30, 55], "to the next line, the longest a line is sung, or the song's end")
        XCTAssertEqual(NotchKaraokeSupport.lines(from: lyrics, offset: 1.5, duration: 55).map(\.start), [11.5, 21.5, 51.5],
                       "the listener's own adjustment moves every line")
        XCTAssertEqual(NotchKaraokeSupport.lines(from: lyrics, offset: 0, duration: 0).last?.end, 60,
                       "a song without a length still ends its last line")
        XCTAssertTrue(NotchKaraokeSupport.lines(from: nil, offset: 0, duration: 55).isEmpty)
        XCTAssertTrue(NotchKaraokeSupport.lines(from: lyrics, offset: .nan, duration: 55).isEmpty)
        XCTAssertTrue(NotchKaraokeSupport.lines(from: NotchLyrics(lines: lyrics.lines, plain: "", instrumental: true),
                                                offset: 0, duration: 55).isEmpty, "an instrumental has no lines to sing")
        XCTAssertTrue(NotchKaraokeSupport.lines(from: NotchLyrics(lines: [], plain: "words", instrumental: false),
                                                offset: 0, duration: 55).isEmpty, "untimed words cannot be followed")
    }

    func testTheStageShowsTheLineBeingSungAndTheNext() {
        let lyrics = NotchLyrics(lines: [NotchLyricLine(time: 10, text: "first"), NotchLyricLine(time: 14, text: ""),
                                         NotchLyricLine(time: 20, text: "second")], plain: "", instrumental: false)
        func verses(_ position: Double, offset: Double = 0) -> [String?] {
            let verses = NotchKaraokeSupport.verses(of: lyrics, at: position, offset: offset)
            return [verses.now, verses.next]
        }
        XCTAssertEqual(verses(2), [nil, "first"], "before the first line there is only the next")
        XCTAssertEqual(verses(11), ["first", "second"], "the next line skips the break")
        XCTAssertEqual(verses(15), ["♪", "second"], "a break reads as a note")
        XCTAssertEqual(verses(25), ["second", nil], "nothing follows the last line")
        XCTAssertEqual(verses(11, offset: 5), [nil, "first"], "the listener's adjustment moves the words")
        let empty = NotchKaraokeSupport.verses(of: NotchLyrics(lines: [], plain: "", instrumental: false), at: 5, offset: 0)
        XCTAssertNil(empty.now)
        XCTAssertNil(empty.next)
    }

    func testAResultNamesItsFourParts() {
        let report = NotchKaraokeScoring.report(take: NotchKaraokeTake(), lines: [])
        let parts = NotchKaraokeSupport.parts(of: report, strings: FeatureStrings.notchKaraoke(.enUS))
        XCTAssertEqual(parts.map(\.title), ["Pitch", "Timing", "Lines", "Steadiness"])
        XCTAssertEqual(parts.map(\.value), [nil, nil, nil, nil], "an empty take has nothing to show for any of them")
    }

    func testAVideosNameGivesItsSong() {
        func song(_ title: String, _ artist: String) -> String? {
            NotchKaraokeSupport.videoSong(title: title, artist: artist).map { "\($0.artist) / \($0.title)" }
        }
        // As a browser names a video, with the artist said twice.
        XCTAssertEqual(song("The Example Band - Paper Lanterns (Official Music Video)", "The Example Band"),
                       "The Example Band / Paper Lanterns")
        XCTAssertEqual(song("Paper Lanterns [Official Video] (4K)", "The Example Band"), "The Example Band / Paper Lanterns")
        // A channel's run-together name is taken apart, or the name's own spelling is used.
        XCTAssertEqual(song("Paper Lanterns (Lyrics)", "TheExampleBandVEVO"), "The Example Band / Paper Lanterns")
        XCTAssertEqual(song("The Example Band - Paper Lanterns", "TheExampleBandVEVO"), "The Example Band / Paper Lanterns")
        XCTAssertNil(song("Paper Lanterns", "Revevo"))
        // Said without brackets, in other brackets, or around a quoted name.
        XCTAssertEqual(song("The Example Band - Paper Lanterns | Official Music Video", "The Example Band"),
                       "The Example Band / Paper Lanterns")
        XCTAssertEqual(song("The Example Band - Paper Lanterns - Official Video", "Some Label"), "The Example Band / Paper Lanterns")
        XCTAssertEqual(song("Paper Lanterns【Official Video】", "The Example Band"), "The Example Band / Paper Lanterns")
        XCTAssertEqual(song("「夜の灯」 Official Music Video", "The Example Band"), "The Example Band / 夜の灯")
        XCTAssertEqual(song("Paper Lanterns (Offizielles Musikvideo)", "The Example Band"), "The Example Band / Paper Lanterns")
        XCTAssertEqual(song("Paper Lanterns – The Example Band", "The Example Band - Topic"), "The Example Band / Paper Lanterns")
        // A channel that is not the artist: the name is taken at its word, once it calls itself a video.
        XCTAssertEqual(song("The Example Band - Paper Lanterns (Official Audio)", "Some Label"), "The Example Band / Paper Lanterns")
        XCTAssertEqual(song("Canción — Bánd (Vídeo Oficial)", "band"), "Bánd / Canción")
        // Another recording keeps its name, and so finds no album's words.
        XCTAssertEqual(song("The Example Band - Paper Lanterns (Live at the Hall)", "The Example Band"),
                       "The Example Band / Paper Lanterns (Live at the Hall)")
        XCTAssertEqual(song("Paper Lanterns (Acoustic Video)", "The Example Band"), nil)
        XCTAssertEqual(song("Paper Lanterns (feat. Someone) (Official Video)", "The Example Band"),
                       "The Example Band / Paper Lanterns (feat. Someone)")
        // A track from a music app says nothing of the kind, dash or no dash.
        XCTAssertNil(song("Paper Lanterns", "The Example Band"))
        XCTAssertNil(song("Symphony No. 5 - Allegro", "An Orchestra"))
        XCTAssertNil(song("Paper Lanterns (Remastered 2011)", "The Example Band"))
        XCTAssertNil(song("(Official Video)", "The Example Band"))
        XCTAssertNil(song("Paper Lanterns ", " The Example Band"))
        // One such word after a dash may be the song's own name.
        XCTAssertNil(song("Paper Lanterns - Video", "Somebody"))
        XCTAssertNil(song("Don't Stop Believin'", "The Example Band"))
        XCTAssertNil(song("", ""))
    }
}
