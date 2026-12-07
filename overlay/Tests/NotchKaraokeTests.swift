// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Karaoke as the app sees it: where it sits in the catalog, when a take may
/// run and when it is over, which words go with it, and that a sung song
/// comes out with a fair score and a few plain remarks.
enum NotchKaraokeTests {
    static func run(_ suite: TestSuite) {
        catalog(suite)
        preferences(suite)
        takes(suite)
        words(suite)
        videos(suite)
        scoring(suite)
        game(suite)
        strings(suite)
    }

    private static func catalog(_ suite: TestSuite) {
        let karaoke = AppFeature.notchKaraoke
        suite.expect(karaoke.group == .dynamicIsland && AppFeature.dynamicIslandExtensions.contains(karaoke)
                     && !AppFeature.notch.initialInstallGroup.contains(karaoke) && !karaoke.installedByDefault
                     && AppFeature.availabilityDefaults[karaoke.availabilityKey] as? Bool == false,
                     "karaoke leaves with the island and comes only when picked, never with an update")
        suite.expect(karaoke.enabledKeys == [DefaultsKey.notchKaraokeEnabled]
                     && Defaults.registeredDefaults[DefaultsKey.notchKaraokeEnabled] as? Bool == false
                     && Defaults.registeredDefaults[DefaultsKey.notchKaraokeAuto] as? Bool == false
                     && SettingsBackupSupport.exportKeys().isSuperset(of: [DefaultsKey.notchKaraokeEnabled,
                                                                           karaoke.availabilityKey]),
                     "karaoke has one switch, off until chosen and carried by a backup")
        suite.expect(karaoke.permissions == [.microphone, .audioCapture] && karaoke.onboardingPermissions.isEmpty
                     && !karaoke.monitorsPermissionChanges(boolFor: { _ in true }) && karaoke.energyProfile == .idle,
                     "karaoke asks for the microphone when a take starts and keeps nothing running between takes")
        suite.expect(karaoke.settingsDestination == FeatureSettingsDestination(notch: .module(.music))
                     && FeatureVisibilitySupport.features(for: .notch).contains(karaoke)
                     && !FeaturePreset.allCases.contains { $0.features.contains(karaoke) },
                     "karaoke is set up with the island's music and joins no preset")
        func users(of permission: AppPermission, on: Set<String>, hidden: String = "",
                   available: Set<AppFeature> = Set(AppFeature.allCases)) -> [AppFeature] {
            AppFeature.activeFeatures(using: permission, isAvailable: { available.contains($0) },
                                      boolFor: { on.contains($0) },
                                      stringFor: { $0 == DefaultsKey.notchHiddenModules ? hidden : nil })
        }
        let chosen: Set<String> = [DefaultsKey.notchKaraokeEnabled, DefaultsKey.notchEnabled]
        suite.expect(users(of: .microphone, on: chosen) == [karaoke]
                     && users(of: .audioCapture, on: chosen).contains(karaoke)
                     && users(of: .microphone, on: [DefaultsKey.notchEnabled]).isEmpty
                     && users(of: .microphone, on: [DefaultsKey.notchKaraokeEnabled]).isEmpty
                     && users(of: .microphone, on: chosen, hidden: "music").isEmpty
                     && users(of: .audioCapture, on: chosen, hidden: "music") == [.mixer]
                     && users(of: .microphone, on: chosen, available: Set(AppFeature.allCases).subtracting([.notch])).isEmpty,
                     "karaoke counts as using the microphone and the Mac's sound only while it can run")
    }

    private static func preferences(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.notch-karaoke"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(true, forKey: AppFeature.notch.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(true, forKey: AppFeature.notchKaraoke.availabilityKey)
        suite.expect(!NotchKaraokeSupport.isEnabled(in: defaults), "installed karaoke waits for its own switch")
        defaults.set(true, forKey: DefaultsKey.notchKaraokeEnabled)
        suite.expect(NotchKaraokeSupport.isEnabled(in: defaults), "karaoke runs once chosen with the island on")
        suite.expect(!NotchKaraokeSupport.isAuto(in: defaults), "and listens to no song it was not asked to")
        defaults.set(true, forKey: DefaultsKey.notchKaraokeAuto)
        suite.expect(NotchKaraokeSupport.isAuto(in: defaults), "until every song is chosen to be scored")
        defaults.set(false, forKey: DefaultsKey.notchKaraokeEnabled)
        suite.expect(!NotchKaraokeSupport.isAuto(in: defaults), "which karaoke switched off takes with it")
        defaults.set(true, forKey: DefaultsKey.notchKaraokeEnabled)
        defaults.set("music", forKey: DefaultsKey.notchHiddenModules)
        suite.expect(!NotchKaraokeSupport.isEnabled(in: defaults), "hidden music takes karaoke with it")
        defaults.removeObject(forKey: DefaultsKey.notchHiddenModules)
        defaults.set(false, forKey: DefaultsKey.notchEnabled)
        suite.expect(!NotchKaraokeSupport.isEnabled(in: defaults), "karaoke does not outlive the island")
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(false, forKey: AppFeature.notchKaraoke.availabilityKey)
        suite.expect(!NotchKaraokeSupport.isEnabled(in: defaults) && defaults.bool(forKey: DefaultsKey.notchKaraokeEnabled),
                     "removing karaoke stops it without erasing its switch")
    }

    private static func playback(_ title: String? = "Song", playing: Bool = true, elapsed: Double = 0,
                                 duration: Double = 200, rate: Double = 1,
                                 sampledAt: Date = Date(timeIntervalSinceReferenceDate: 1_000),
                                 player: Int32? = 42, hasPosition: Bool = true) -> NotchPlayback {
        let track = RadialNowPlayingSnapshot(title: title, artist: "Artist", album: nil, artworkData: nil,
                                             appBundleIdentifier: "com.apple.Music", appPID: player)
        return NotchPlayback(track: track, isPlaying: playing, elapsed: elapsed, duration: duration, rate: rate,
                             sampledAt: sampledAt, canSeek: true, hasPosition: hasPosition)
    }

    private static func takes(_ suite: TestSuite) {
        let song = NotchKaraokeSupport.song(of: playback(" Song "))
        suite.expect(song == NotchKaraokeSupport.Song(title: "Song", player: 42), "a take belongs to a song and its player")
        suite.expect(NotchKaraokeSupport.isOver(nil, song: song, position: 50)
                     && NotchKaraokeSupport.isOver(playback("Next"), song: song, position: 50)
                     && NotchKaraokeSupport.isOver(playback(player: 7), song: song, position: 50)
                     && NotchKaraokeSupport.isOver(playback("Son of a Gun"), song: song, position: 50)
                     && NotchKaraokeSupport.isOver(playback("Song (Live)", duration: 260), song: song, position: 50, duration: 200),
                     "a take ends when nothing plays, another song starts or another player takes over")
        suite.expect(!NotchKaraokeSupport.isOver(playback(playing: false, elapsed: 50), song: song, position: 50)
                     && !NotchKaraokeSupport.isOver(playback(elapsed: 120), song: song, position: 50)
                     && !NotchKaraokeSupport.isOver(playback(elapsed: 1), song: song, position: 50)
                     && !NotchKaraokeSupport.isOver(playback(elapsed: 51, duration: 214), song: song, position: 50)
                     && !NotchKaraokeSupport.isOver(playback(elapsed: 199), song: song, position: 198),
                     "a pause, a seek, a corrected length and the song's last seconds leave a take running")
        suite.expect(!NotchKaraokeSupport.isOver(playback(""), song: song, position: 50)
                     && !NotchKaraokeSupport.isOver(playback("Song - Site"), song: song, position: 50),
                     "a name yet to be said again, or said with its site's after it, is still the same song")
        suite.expect(!NotchKaraokeSupport.isOver(playback(playing: false, elapsed: 199.5), song: song, position: nil)
                     && NotchKaraokeSupport.isOver(playback(elapsed: 0.5, duration: 260), song: song, position: 199, duration: 200),
                     "a take waits for a stopped song to play, and ends when a longer one of the same name follows")
        let length = NotchKaraokeSupport.length
        suite.expect(length(0, playback(elapsed: 5), song, nil) == 200 && length(200, playback(elapsed: 51, duration: 214), song, 50) == 214
                     && length(200, playback(elapsed: 0.5, duration: 260), song, 50) == 200
                     && length(200, playback("Song (Live)", elapsed: 51, duration: 260), song, 50) == 200,
                     "a take keeps its own song's length, corrections and all, and not the next recording's")
        let failures = NotchKaraokeSupport.failures
        suite.expect(failures(1, .unavailable, 0.2, true) == 2 && failures(1, .silent, 8, true) == 2
                     && failures(1, .silent, 8, false) == 1 && failures(3, .moved, 2, true) == 3
                     && failures(3, .unavailable, 95, true) == 1,
                     "only readings of the song that fail in a row count against a take")
        suite.expect(NotchKaraokeSupport.isOver(playback(playing: false, elapsed: 199.5), song: song, position: 199)
                     && NotchKaraokeSupport.isOver(playback(elapsed: 0.5), song: song, position: 199)
                     && !NotchKaraokeSupport.isOver(playback(elapsed: 0.5, duration: 0), song: song, position: 199)
                     && !NotchKaraokeSupport.isOver(playback(elapsed: 0.5), song: song, position: nil),
                     "a song that stops at its end or starts over ends its take, and a stream without a length does not")

        let read = Date(timeIntervalSinceReferenceDate: 1_000)
        let clock = NotchKaraokeSupport.clock(for: playback(elapsed: 30, sampledAt: read),
                                              now: read.addingTimeInterval(2), uptime: 500)
        suite.expect(clock.readAt == 498 && clock.position(at: 500) == 32 && clock.position(at: 510) == 42
                     && clock.position(at: 490) == 30 && clock.position(at: 5_000) == 200,
                     "the take's clock follows the player's reading on the system's uptime, within the song")
        suite.expect(NotchKaraokeSupport.clock(for: playback(elapsed: 30, rate: 1.5, sampledAt: read), now: read, uptime: 500)
                        .position(at: 510) == 45
                     && NotchKaraokeSupport.clock(for: playback(playing: false, elapsed: 30), now: read, uptime: 500)
                        .position(at: 510) == nil
                     && NotchKaraokeSupport.clock(for: playback(elapsed: 30, hasPosition: false), now: read, uptime: 500)
                        .position(at: 510) == nil
                     && NotchKaraokeClock().position(at: 1) == nil,
                     "the clock keeps the player's pace and is nowhere while the song is paused or tells no position")
    }

    private static func words(_ suite: TestSuite) {
        let lyrics = NotchLyrics(lines: [NotchLyricLine(time: 10, text: "first"), NotchLyricLine(time: 14, text: ""),
                                         NotchLyricLine(time: 20, text: "second"), NotchLyricLine(time: 50, text: "last")],
                                 plain: "", instrumental: false)
        let lines = NotchKaraokeSupport.lines(from: lyrics, offset: 0, duration: 55)
        suite.expect(lines.map(\.text) == ["first", "second", "last"] && lines.map(\.start) == [10, 20, 50]
                     && lines.map(\.end) == [14, 30, 55],
                     "a sung line runs to the next one, to the longest a line is sung or to the song's end")
        suite.expect(NotchKaraokeSupport.lines(from: lyrics, offset: 1.5, duration: 55).map(\.start) == [11.5, 21.5, 51.5]
                     && NotchKaraokeSupport.lines(from: nil, offset: 0, duration: 55).isEmpty
                     && NotchKaraokeSupport.lines(from: NotchLyrics(lines: lyrics.lines, plain: "", instrumental: true),
                                                  offset: 0, duration: 55).isEmpty
                     && NotchKaraokeSupport.lines(from: NotchLyrics(lines: [], plain: "words", instrumental: false),
                                                  offset: 0, duration: 55).isEmpty,
                     "lines follow the listener's adjustment, and only timed words of a sung song make any")
        func verses(_ position: Double) -> [String?] {
            let verses = NotchKaraokeSupport.verses(of: lyrics, at: position, offset: 0)
            return [verses.now, verses.next]
        }
        suite.expect(verses(2) == [nil, "first"] && verses(11) == ["first", "second"] && verses(15) == ["♪", "second"]
                     && verses(55) == ["last", nil],
                     "the stage shows the line being sung over the next one, and a break as a note")
    }

    /// A singer on a melody of held notes, as the microphone would deliver it.
    private static func take(cents: Double, seconds: Double = 24) -> NotchKaraokeTake {
        let rate = 16_000.0
        let melody: [Double] = [60, 62, 64, 65, 67, 65, 64, 62]
        let listener = NotchKaraokeListener(microphoneRate: rate)
        var phase = 0.0
        var block = [Float](repeating: 0, count: 512)
        for index in 0..<Int(seconds * rate / 512) {
            let start = Double(index * 512) / rate
            for sample in 0..<512 {
                let time = start + Double(sample) / rate
                // Each note is held for most of two seconds, then a breath.
                let sounding = time.truncatingRemainder(dividingBy: 2) < 1.6
                let note = melody[Int(time / 2) % melody.count] + cents / 100
                phase += 2 * .pi * 440 * pow(2, (note - 69) / 12) / rate
                block[sample] = sounding ? Float(0.2 * sin(phase) + 0.08 * sin(2 * phase)) : 0
            }
            block.withUnsafeBufferPointer {
                _ = listener.hearVoice($0, sampleRate: rate, at: start + 0.032, position: { $0 })
            }
        }
        return listener.take
    }

    private static func scoring(_ suite: TestSuite) {
        let english = FeatureStrings.notchKaraoke(.enUS)
        let lines = (0..<12).map { NotchKaraokeLine(start: Double($0) * 2, end: Double($0) * 2 + 2, text: "Line \($0 + 1)") }
        let good = NotchKaraokeScoring.report(take: take(cents: 0), lines: lines)
        // Without the song a note is held against the scale, which can tell a
        // quarter of a semitone flat from sharp and not much more.
        let flat = NotchKaraokeScoring.report(take: take(cents: -25), lines: lines)
        suite.expect((good.score ?? 0) >= 85 && good.linesSung == 12 && !good.comparedWithSong && abs(good.tuning) <= 10,
                     "a singer on the notes of every line scores well against the scale")
        suite.expect((flat.pitch ?? 100) < (good.pitch ?? 0) - 20 && flat.tuning == -25
                     && NotchKaraokeFeedback.bullets(for: flat, strings: english).contains("Pitch: 25 cents flat, aim higher"),
                     "a flat singer scores lower and is told by how much")
        let remarks = NotchKaraokeFeedback.bullets(for: good, strings: english)
        suite.expect(!remarks.isEmpty && remarks.count <= 4 && remarks.allSatisfy { $0.count <= 70 && !$0.contains("%d") }
                     && remarks == NotchKaraokeFeedback.bullets(for: good, strings: english),
                     "feedback is a few short remarks, the same every time for the same take")
        let silence = NotchKaraokeScoring.report(take: NotchKaraokeTake(), lines: lines)
        suite.expect(silence.score == nil
                     && NotchKaraokeFeedback.bullets(for: silence, strings: english) == [english.feedbackTooShort]
                     && NotchKaraokeSupport.parts(of: silence, strings: english).map(\.title)
                        == [english.pitch, english.timing, english.lines, english.steadiness],
                     "a take without singing gets no score, one remark, and its four parts left blank")
        let data = try? JSONEncoder().encode(flat)
        suite.expect(data.flatMap { try? JSONDecoder().decode(NotchKaraokeReport.self, from: $0) } == flat,
                     "a report is plain data that survives being written out and read back")
    }

    /// One recording as the catalog's search answers with it.
    private static func record(_ title: String, _ artist: String, _ album: String, _ duration: Double,
                               timed: Bool = true) -> [String: Any] {
        ["id": Int(duration), "trackName": title, "artistName": artist, "albumName": album, "duration": duration,
         "instrumental": false, "plainLyrics": "First line\nSecond line",
         "syncedLyrics": timed ? "[00:12.00] First line\n[00:16.50] Second line\n[03:50.00] Last line" : ""]
    }

    private static func videos(_ suite: TestSuite) {
        func found(_ records: [[String: Any]], for song: NotchMusicIdentity) -> (lyrics: NotchLyrics, borrowed: Bool)? {
            (try? JSONSerialization.data(withJSONObject: records)).flatMap { NotchLyricsSupport.videoLyrics(in: $0, for: song) }
        }
        // A music video as a browser names it: 4:32, where the album's song is 4:09.
        let named = RadialNowPlayingSnapshot(title: "The Example Band - Paper Lanterns (Official Music Video)",
                                             artist: "The Example Band", album: nil, artworkData: nil,
                                             appBundleIdentifier: "com.apple.Safari", appPID: 42)
        let video = NotchMusicIdentity(NotchPlayback(track: named, isPlaying: true, elapsed: 0, duration: 272, rate: 1,
                                                     sampledAt: Date(timeIntervalSinceReferenceDate: 1_000), canSeek: true))
        let album = record("Paper Lanterns", "The Example Band", "Lanterns", 249)
        guard let song = NotchLyricsSupport.videoSong(of: video) else {
            return suite.expect(false, "a video's name gives the song it is of")
        }
        suite.expect(song.title == "Paper Lanterns" && song.artist == "The Example Band" && song.duration == 272
                     && song.bundle == video.bundle && song.pid == video.pid,
                     "a video's name gives the song it is of, as the same recording")
        suite.expect(NotchLyricsSupport.videoSong(of: song) == nil, "a song's own name is no video's")
        let borrowed = found([album, record("Paper Lanterns", "Somebody Else", "Covers", 250),
                              record("Paper Lanterns", "The Example Band", "Lanterns", 248, timed: false)], for: song)
        suite.expect(borrowed?.borrowed == true && borrowed?.lyrics.lines.count == 3,
                     "the album's timed words are borrowed for its video")
        suite.expect(found([record("Paper Lanterns", "The Example Band", "Lanterns", 271), album], for: song)?.borrowed == false,
                     "a recording of the video's own length is taken as it is")
        let untimed = record("Paper Lanterns", "The Example Band", "Lanterns", 272, timed: false)
        suite.expect(found([untimed, album], for: song)?.borrowed == true
                     && found([untimed], for: song).map { !$0.borrowed && $0.lyrics.lines.isEmpty } == true,
                     "unless it has no times and another has: words to follow are worth more than words to read")
        suite.expect(found([record("Paper Lanterns", "The Example Band", "Lanterns", 249, timed: false)], for: song) == nil
                     && found([record("Paper Lanterns", "The Example Band", "Lanterns", 90)], for: song) == nil
                     && found([record("Other Song", "The Example Band", "Lanterns", 249)], for: song) == nil,
                     "nothing is borrowed without times, from a recording far from the video's length, or from another song")

        var memory = NotchLyricsMemory()
        memory.select(video)
        let reach = NotchLyricsMemory.ownReach + NotchKaraokeSupport.videoSlack
        guard let borrowed, memory.replace(borrowed.lyrics, for: video, reach: reach) else {
            return suite.expect(false, "borrowed words are kept for the video")
        }
        suite.expect(memory.borrowed && !memory.fitted && memory.reach == reach && memory.offset == 0,
                     "borrowed words keep no time of their own until they are lined up")
        memory.adjustOffset(by: 0.25)
        suite.expect(memory.offset == 0.25 && !memory.fitted, "and a nudge does not line them up")
        memory.align(line: 0, at: 30.1)
        suite.expect(memory.offset == 18 && memory.fitted, "the line pointed at is put where it was heard")
        memory.align(line: 0, at: 500)
        memory.align(line: 9, at: 30)
        suite.expect(memory.offset == 18 && memory.fitted,
                     "a line further off than a video is from its song, or one that is not there, moves nothing")
        memory.adjustOffset(by: -0.5)
        suite.expect(memory.offset == 17.5 && memory.fitted, "lined up, they are nudged from there")
        memory.resetOffset()
        suite.expect(memory.offset == 0 && !memory.fitted, "and put back, they are to be lined up again")
        var own = NotchLyricsMemory()
        own.select(video)
        _ = own.replace(borrowed.lyrics, for: video)
        own.adjustOffset(by: 25)
        suite.expect(!own.borrowed && own.fitted && own.offset == 10, "a recording's own words move as far as they always have")
        own.resetOffset()
        suite.expect(own.fitted && own.offset == 0, "and are in line wherever they are put")
        memory.select(song)
        suite.expect(!memory.borrowed && memory.fitted && memory.offset == 0 && memory.lyrics == nil,
                     "and the next recording starts over")
    }

    private static func game(_ suite: TestSuite) {
        // A song of its own accord: one that plays, says where it is, has a
        // name, and is about as long as songs are.
        suite.expect(NotchKaraokeSupport.startsItself(on: playback())
                     && !NotchKaraokeSupport.startsItself(on: playback(playing: false))
                     && !NotchKaraokeSupport.startsItself(on: playback(hasPosition: false))
                     && !NotchKaraokeSupport.startsItself(on: playback(" "))
                     && !NotchKaraokeSupport.startsItself(on: playback(duration: 20))
                     && !NotchKaraokeSupport.startsItself(on: playback(duration: 3_600)),
                     "a take starts by itself on a playing song, not on a jingle, a film or a player that says nothing")

        // One note carried on, handed over a few moments at a time.
        func sung(_ judge: inout NotchKaraokeJudge, _ count: Int, from start: Int, on: Bool) {
            let points = (start..<start + count).map {
                NotchKaraokeTrace.Point(time: Double($0) / 30, note: 60, lean: on ? 5 : 48, on: on)
            }
            for chunk in stride(from: 0, to: count, by: 5) { judge.hear(Array(points[chunk..<min(count, chunk + 5)])) }
        }
        var judge = NotchKaraokeJudge()
        sung(&judge, 7 * NotchKaraokeJudge.stretch, from: 0, on: true)
        let run = judge.tally
        suite.expect(run.judged == 7 && run.count(of: .perfect) == 7 && run.combo == 7 && run.landed && run.multiplier == 2
                     && run.points == 4 * 100 + 3 * 200,
                     "notes held on the song land twice a second, and a run of them comes to be worth double")
        sung(&judge, 2 * NotchKaraokeJudge.stretch, from: 7 * NotchKaraokeJudge.stretch, on: false)
        suite.expect(judge.tally.combo == 0 && judge.tally.longest == 7 && judge.tally.last == .miss
                     && judge.tally.count(of: .miss) == 2 && judge.tally.points == run.points,
                     "a miss ends the run and takes nothing back")
        sung(&judge, NotchKaraokeJudge.least + 2, from: 9 * NotchKaraokeJudge.stretch, on: true)
        suite.expect(judge.tally.judged == 9, "a call waits for its stretch")
        judge.rest()
        suite.expect(judge.tally.judged == 10 && judge.tally.last == .perfect && judge.tally.combo == 1
                     && judge.tally.hits.reduce(0, +) == 10,
                     "and what is in hand when the song ends is judged as it stands")
        var quiet = NotchKaraokeJudge()
        quiet.hear([NotchKaraokeTrace.Point(time: 0, note: 60, lean: 0, on: true)])
        quiet.rest()
        suite.expect(quiet.tally.judged == 0 && !quiet.tally.landed, "a scrap of sound is nobody's singing")
        // Somebody is singing along once two stretches have landed on the
        // song's own notes. Notes held against the scale never say so.
        func held(_ count: Int, sure: Bool) -> [NotchKaraokeTrace.Point] {
            (0..<count).map { NotchKaraokeTrace.Point(time: Double($0) / 30, note: 60, lean: 5, on: true, sure: sure) }
        }
        var joining = NotchKaraokeJudge()
        joining.hear(held(NotchKaraokeJudge.stretch, sure: true))
        suite.expect(joining.tally.followed == 1 && !joining.tally.landed && joining.tally.points == 100,
                     "one stretch on the song's notes can be the song in the room")
        joining.hear(held(NotchKaraokeJudge.stretch, sure: true))
        suite.expect(joining.tally.landed, "and a second one is a voice singing along")
        var unsure = NotchKaraokeJudge()
        unsure.hear(held(6 * NotchKaraokeJudge.stretch, sure: false))
        suite.expect(unsure.tally.count(of: .perfect) == 6 && unsure.tally.followed == 0 && !unsure.tally.landed,
                     "notes held against the scale count for points and bring out no words")

        suite.expect(run.total(score: 100) == run.points * 2 && run.total(score: 0) == run.points
                     && run.total(score: nil) == 0 && run.total(score: 50) % 10 == 0,
                     "the score says what the points are worth, and a take without one has none")
        suite.expect([0, 39, 40, 59, 60, 74, 75, 89, 90, 100].map(NotchKaraokeTally.stars(for:)) == [1, 1, 2, 2, 3, 3, 4, 4, 5, 5],
                     "stars follow the score")
        let best = NotchKaraokeBest(points: 5_000, score: 80, title: "Song", artist: "Artist", date: Date(timeIntervalSince1970: 0))
        suite.expect(NotchKaraokeBest.isBeaten(nil, by: 10) && !NotchKaraokeBest.isBeaten(nil, by: 0)
                     && NotchKaraokeBest.isBeaten(best, by: 5_010) && !NotchKaraokeBest.isBeaten(best, by: 5_000) && best.stars == 4,
                     "the best take is only beaten by more points")
        let kept = try? JSONDecoder().decode(NotchKaraokeBest.self, from: JSONEncoder().encode(best))
        suite.expect(kept == best, "and is kept as it was")

        let fireworks = (1...5).map { NotchKaraokeFirework(stars: $0, seed: 7) }
        suite.expect(fireworks[0] == NotchKaraokeFirework(stars: 1, seed: 7) && fireworks[4] != NotchKaraokeFirework(stars: 5, seed: 8),
                     "a take's firework is its own, and the same each time it is drawn")
        suite.expect(zip(fireworks, fireworks.dropFirst()).allSatisfy { $0.sparks.count < $1.sparks.count && $0.duration <= $1.duration }
                     && fireworks[4].bursts.count == 5 && fireworks[0].bursts.count == 1,
                     "and the better the take, the more goes off for it")
        suite.expect(Set((0..<60).map { NotchKaraokeFirework(stars: 3, seed: $0).side }).count == 3,
                     "from the left of the island, the right of it or under it")
        suite.expect(fireworks.allSatisfy { firework in
            firework.sparks.allSatisfy { firework.place(of: $0, at: firework.duration + 0.01) == nil }
                && firework.place(of: firework.sparks[0], at: -1) == nil
        }, "and nothing is left in the air once it is over")

        // The show a take ends with: one of a few acts for that take, and
        // more of them at once the better it was.
        let shows = (1...5).map { NotchKaraokeShow(stars: $0, seed: 7) }
        suite.expect(shows[2] == NotchKaraokeShow(stars: 3, seed: 7) && shows[2] != NotchKaraokeShow(stars: 3, seed: 8)
                     && shows.map(\.acts.count) == [1, 1, 2, 2, 3] && shows.allSatisfy { Set($0.acts).count == $0.acts.count },
                     "a take's show is its own, with more acts in it the better the take")
        let drawn = (0..<80).map { NotchKaraokeShow(stars: 1, seed: $0) }
        suite.expect(Set(drawn.map(\.acts[0])).count == NotchKaraokeShow.Act.allCases.count && Set(drawn.map(\.side)).count == 3,
                     "every act has its takes, and comes out of every side of the island")
        suite.expect((0..<40).allSatisfy { seed in
            let show = NotchKaraokeShow(stars: 1 + seed % 5, seed: UInt64(seed))
            let after = show.duration + 0.01
            return show.duration > 0.5 && show.duration < 4 && show.palette.count == 3
                && (show.firework != nil) == show.acts.contains(.fireworks) && (show.floor != nil) == show.acts.contains(.floor)
                && show.outlines.isEmpty != show.acts.contains(.stars) && show.beams.isEmpty != show.acts.contains(.lights)
                && show.rays.isEmpty != show.acts.contains(.rays) && show.confetti.isEmpty != show.acts.contains(.confetti)
                && NotchKaraokeShow.neon.contains(show.palette)
                && show.outlines.allSatisfy { show.place(of: $0, at: after) == nil && show.place(of: $0, at: $0.at - 0.01) == nil }
                && show.beams.allSatisfy { show.aim(of: $0, at: after) == nil }
                && show.rays.allSatisfy { show.place(of: $0, at: after) == nil }
                && show.glints.allSatisfy { show.place(of: $0, at: after) == nil }
                && show.comets.allSatisfy { show.place(of: $0, at: after) == nil }
                && show.bulbs.allSatisfy { show.glow(of: $0, at: after) == nil } && show.sign(at: after) == 0
                && show.confetti.allSatisfy { show.place(of: $0, at: after) == nil }
                && (show.floor.map { show.light(of: $0, column: 0, row: 0, at: after) == nil } ?? true)
        }, "each act is what the show says plays, in one pair of colours, and all of it is out by the end")
        // What is about the island is the same on both sides of it.
        let lamps = NotchKaraokeShow(stars: 5, seed: 3, acts: [.lights])
        suite.expect(lamps.acts == [.lights] && lamps.beams.count == 6 && stride(from: 0.0, to: lamps.duration, by: 0.1).allSatisfy { time in
            stride(from: 0, to: lamps.beams.count, by: 2).allSatisfy { pair in
                let left = lamps.aim(of: lamps.beams[pair], at: time), right = lamps.aim(of: lamps.beams[pair + 1], at: time)
                return lamps.beams[pair].slot == -lamps.beams[pair + 1].slot && abs((left?.angle ?? 0) + (right?.angle ?? 0)) < 1e-9
            }
        }, "the lamps on one side of the island do what those on the other do, in a mirror")

        let text = FeatureStrings.notchKaraoke(.enUS)
        suite.expect(NotchKaraokeHit.allCases.map { NotchKaraokeSupport.word(for: $0, strings: text) } == ["Miss", "Good", "Great", "Perfect"]
                     && NotchKaraokeSupport.counts(of: run, strings: text).map(\.value) == [7, 0, 0, 0],
                     "each call has its word, and a result lists them best first")
    }

    private static func strings(_ suite: TestSuite) {
        let english = FeatureStrings.notchKaraoke(.enUS)
        for language in AppLanguage.allCases {
            let text = FeatureStrings.notchKaraoke(language)
            let strings = Mirror(reflecting: text).children.compactMap { $0.value as? String }
            suite.expect(strings.count == 50 && strings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                         "karaoke has complete user-facing strings in \(language.rawValue)")
            if language != .enUS {
                suite.expect(text.description != english.description && text.hint != english.hint
                             && text.feedbackFlat != english.feedbackFlat && text.ready != english.ready,
                             "karaoke is translated in \(language.rawValue)")
            }
        }
    }
}
