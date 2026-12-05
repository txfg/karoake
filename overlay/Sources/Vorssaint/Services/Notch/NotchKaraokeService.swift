// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Combine

/// The voice while a take runs, for the page that shows it. Apart from the
/// service, so that what moves fifteen times a second redraws only itself.
final class NotchKaraokeMeter: ObservableObject {
    /// The voice is holding a note.
    @Published fileprivate(set) var voiced = false
    /// That note is one the song is sounding.
    @Published fileprivate(set) var on = false
    /// How far it sits from that note, in cents to the nearest five, sharp
    /// positive.
    @Published fileprivate(set) var lean = 0.0
    /// The take is being heard, so its picture is moving.
    @Published fileprivate(set) var moving = false
    /// The take's count so far: points, combo, and how the last stretch landed.
    @Published fileprivate(set) var tally = NotchKaraokeTally()
    /// The last few seconds, which the page reads as it draws them. Not
    /// published: the picture is redrawn on its own clock.
    fileprivate(set) var trace = NotchKaraokeTrace()
    /// When the take was last heard, which is where a picture at rest stays.
    fileprivate(set) var heardAt = 0.0

    fileprivate func count(_ tally: NotchKaraokeTally) {
        if self.tally != tally { self.tally = tally }
    }

    fileprivate func show(_ trace: NotchKaraokeTrace, at time: Double) {
        self.trace = trace
        heardAt = time
        if !moving { moving = true }
        let latest = trace.latest(at: time)
        let lean = latest.map { (Double($0.lean) / 5).rounded() * 5 } ?? 0
        if voiced != (latest != nil) { voiced = latest != nil }
        if on != (latest?.on ?? false) { on = latest?.on ?? false }
        if self.lean != lean { self.lean = lean }
    }

    /// Nothing is being heard: a pause, or no take at all.
    fileprivate func rest(forgetting: Bool = false) {
        if moving { moving = false }
        if voiced { voiced = false }
        if on { on = false }
        if lean != 0 { lean = 0 }
        guard forgetting else { return }
        trace.clear()
        if tally != NotchKaraokeTally() { tally = NotchKaraokeTally() }
    }
}

/// Sings along: hears the voice through the microphone while a song plays,
/// reads the song's own notes off its player, and says how it went when the
/// song is over. Off unless chosen, and listening only from Start to the
/// song's end, or through every song where that was chosen too. The song is
/// read as it plays and never altered, and nothing heard is stored or sent:
/// a take is a list of pitches, dropped once scored. Only the best take's
/// points are kept, with the name and the cover of its song.
final class NotchKaraokeService: ObservableObject {
    static let shared = NotchKaraokeService()

    enum Phase: Equatable { case idle, starting, singing, finished }
    /// Why the last press of Start began nothing.
    enum Trouble: Equatable { case microphone, muted, position }

    @Published private(set) var phase: Phase = .idle
    /// The last take's score, kept until the next take or the feature goes.
    @Published private(set) var result: NotchKaraokeResult?
    @Published private(set) var trouble: Trouble?
    /// Somebody is singing along with the take. One asked for is sung from
    /// its start. One that began by itself is only listened to until the
    /// first of the singing lands, and shows and asks for nothing before.
    @Published private(set) var engaged = false
    /// A take that was sung has ended and its score is being worked out.
    @Published private(set) var scoring = false
    /// The best take there has been, and its song's cover.
    @Published private(set) var best: NotchKaraokeBest?
    @Published private(set) var bestCover: NSImage?
    let meter = NotchKaraokeMeter()

    /// A take is running or about to. The player stays read for as long,
    /// with or without a page showing it.
    var isSinging: Bool { phase == .starting || phase == .singing }
    /// A take somebody sings holds the song's words, page or no page.
    var holdsWords: Bool { isSinging && engaged }
    /// The player is to be read with the island closed too: for a take's
    /// song, and for the next song to come where each one is to be sung.
    var followsPlayer: Bool { isSinging || NotchKaraokeSupport.isAuto() }

    private var recorder: NotchKaraokeRecorder?
    private var song: NotchKaraokeSupport.Song?
    private var clock = NotchKaraokeClock()
    /// The song's length as the take knows it, which the player's next
    /// reading may already have swapped for another recording's.
    private var length = 0.0
    private var playbackWatch: AnyCancellable?
    private var muteWatch: AnyCancellable?
    /// The take has heard its song play, and so can tell it ending.
    private var played = false
    private var reader: NotchAudioLevelReader?
    private var readerID: UUID?
    private var readerStarted = 0.0
    private var readFailures = 0
    private var readRetry: DispatchWorkItem?
    private var pauseEnd: DispatchWorkItem?
    private var startEnd: DispatchWorkItem?
    /// Keeps the Mac and its display awake for a take: nobody touches a key
    /// while they sing, and the words are read off the screen.
    private var awake: NSObjectProtocol?
    private var microphoneLost = false
    private var meterWatched = false
    /// The take began by itself.
    private var auto = false
    /// The song the last take was of, which no take starts on by itself again.
    private var lastSong: NotchKaraokeSupport.Song?
    /// Its artist and cover, for a best take to be remembered by. The cover
    /// is kept as the player gave it, and only made a picture of if the take
    /// turns out to be the best.
    private var artist = ""
    private var cover: Data?
    private var shownCover: NSImage?
    /// The take is ending because its song sat paused, or because the
    /// player said the song was over.
    private var pausedOut = false
    private var songOver = false
    /// Where in the song a take that began by itself was joined, which is
    /// where its words start counting.
    private var joinedAt: Double?
    private var autoBegan = 0.0
    private var autoWatch: AnyCancellable?
    private var bestRead = false
    /// Watches the lyrics lookup, to try a video's song where it found none.
    private var wordsWatch: AnyCancellable?
    /// Names the take in hand, so one that was let go answers nobody.
    private var take = 0

    private init() {}

    func syncWithPreferences() {
        guard !NotchKaraokeSupport.isEnabled() else {
            if wordsWatch == nil {
                // Told as the lookup settles, and asked once it has.
                wordsWatch = NotchLyricsService.shared.$state.sink { state in
                    guard state == .unavailable else { return }
                    DispatchQueue.main.async { NotchLyricsService.shared.lookUpVideo() }
                }
            }
            if !bestRead {
                bestRead = true
                (best, bestCover) = NotchKaraokeBestStore.read()
            }
            // Each song as its player names it, for a take to start on by
            // itself where that was chosen. Asked on the next turn of the
            // main queue, once the reading has been taken in.
            if NotchKaraokeSupport.isAuto() {
                if autoWatch == nil {
                    autoWatch = NotchMusicService.shared.$playback.sink { [weak self] _ in
                        DispatchQueue.main.async { self?.startItself() }
                    }
                }
            } else {
                autoWatch = nil
                // A take nobody asked for or sings does not outlive the choice.
                if isSinging, auto, !engaged, recorder != nil { cancel() }
            }
            return
        }
        wordsWatch = nil
        autoWatch = nil
        lastSong = nil
        bestRead = false
        if best != nil { best = nil }
        if bestCover != nil { bestCover = nil }
        NotchLyricsService.shared.dropBorrowed()
        cancel()
        NotchKaraokeStage.shared.hide()
        if phase != .idle { phase = .idle }
        if result != nil { result = nil }
        if trouble != nil { trouble = nil }
    }

    /// Lets a running take go without a score, and a score go from under the
    /// island. The score itself stays on its page. The island is told its
    /// song's player is free again, unless it is the island that asks.
    func cancel(telling: Bool = true) {
        take += 1
        if scoring { scoring = false }
        let wasSinging = isSinging
        if wasSinging {
            recorder?.stop()
            release()
            phase = .idle
        }
        // A take that began by itself and came to nothing takes nobody's
        // points from under the island with it.
        if !(wasSinging && auto) { NotchKaraokeStage.shared.hide() }
        if wasSinging, telling { NotchService.shared.karaokeChanged() }
    }

    /// The island is leaving, with its display or by a setting. The song may
    /// well go on without it, so a running take is scored on what it heard.
    func islandLeft() {
        if phase == .starting { cancel(telling: false) } else { finish() }
        NotchKaraokeStage.shared.hide()
    }

    /// Starts a take of the song that is playing. macOS is asked for the
    /// microphone the first time, and a refusal is left for the page to show.
    func start() {
        // A take that began by itself and waits for a voice is the one asked
        // for now: it is sung from here.
        if isSinging, auto, !engaged, recorder != nil {
            engage()
            auto = false
            return
        }
        guard canStart, let playback = NotchMusicService.shared.playback else { return }
        // Without a position there is no telling which line is being sung,
        // and a microphone muted from here would hear nobody.
        guard playback.hasPosition else { refuse(.position); return }
        guard !MicMuteService.shared.isMuted else { refuse(.muted); return }
        // Asked of macOS each time: the answer can change in System Settings
        // without this app ever coming to the front.
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            begin(playback, auto: false)
        case .notDetermined:
            let asked = NotchKaraokeSupport.song(of: playback)
            let askedAt = ProcessInfo.processInfo.systemUptime
            Permissions.shared.requestMicrophone { [weak self] granted in
                // An answer that took its time finds another song playing, or
                // nobody waiting to sing, and opens no microphone for either.
                guard granted, let playing = NotchMusicService.shared.playback,
                      asked.isSame(as: NotchKaraokeSupport.song(of: playing)),
                      ProcessInfo.processInfo.systemUptime - askedAt < NotchKaraokeSupport.answerWait else { return }
                self?.start()
            }
        default:
            refuse(nil)
            Permissions.shared.refreshMicrophonePermission()
        }
    }

    /// Starts a take of the song that just began, where every song is to be
    /// scored. Only with the microphone already allowed and open to use: a
    /// song starting is no moment to ask for it. Nothing shows until somebody
    /// sings.
    private func startItself(again: Bool = true) {
        guard canStart, NotchKaraokeSupport.isAuto(), let playback = NotchMusicService.shared.playback,
              NotchKaraokeSupport.startsItself(on: playback) else { return }
        let song = NotchKaraokeSupport.song(of: playback)
        // A song without a name is the same as none in particular.
        if let lastSong, !lastSong.title.isEmpty, lastSong.isSame(as: song) { return }
        // Nowhere to show a take, a microphone not to be used, or one that
        // was opened a moment ago: not now.
        let now = ProcessInfo.processInfo.systemUptime
        guard NotchService.shared.acceptsUserInteraction, now - autoBegan >= NotchKaraokeSupport.autoPause else {
            // The player may say nothing more of this song, so it is looked
            // at once more, a moment from now.
            if again {
                DispatchQueue.main.asyncAfter(deadline: .now() + NotchKaraokeSupport.autoPause) { [weak self] in
                    self?.startItself(again: false)
                }
            }
            return
        }
        guard !MicMuteService.shared.isMuted, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        autoBegan = now
        begin(playback, auto: true)
    }

    /// Ends the take and scores what was sung of it.
    func finish() {
        if phase == .starting { cancel(); return }
        guard phase == .singing, let recorder else { return }
        let current = take
        let title = song?.title ?? ""
        let (artist, cover, shownCover) = (self.artist, self.cover, self.shownCover)
        let (auto, sang, joined, ended) = (self.auto, engaged, joinedAt, pausedOut || songOver)
        // The words are still this song's: asked for before anything lets them go.
        let lyrics = NotchLyricsService.shared
        // Words not yet lined up with this recording say nothing of when
        // a line was sung.
        // A take joined late is not marked down for the lines before it.
        let lines = (engaged && lyrics.fitted
            ? NotchKaraokeSupport.lines(from: lyrics.lyrics, offset: lyrics.offset, duration: clock.duration) : [])
            .filter { $0.start >= (joined ?? 0) - NotchKaraokeSupport.joinLead }
        // The page a take was sung on stays until its result takes its place.
        if sang { scoring = true }
        release()
        recorder.finish(lines: lines) { [weak self] report, tally in
            guard let self, self.take == current, self.phase == .singing else { return }
            if self.scoring { self.scoring = false }
            guard NotchKaraokeSupport.isEnabled() else { self.phase = .idle; return }
            // A song left paused is still to be sung when it plays on, and
            // one that played out may be sung the next time it comes round.
            // One that was finished by hand is left alone until another.
            if ended { self.lastSong = nil }
            guard sang || !auto, let score = report.score else {
                // Nobody sang along with a take that began by itself, and it
                // ends as quietly as it ran, with the last take's result
                // where it was. One that was sung or asked for says why it
                // has no score.
                if auto, !sang {
                    self.phase = self.result == nil ? .idle : .finished
                } else {
                    self.result = NotchKaraokeResult(title: title, report: report, tally: tally)
                    self.phase = .finished
                    NotchKaraokeStage.shared.remark(for: NotchKaraokeSupport.scoreStay)
                }
                NotchService.shared.karaokeChanged()
                self.startItself()
                return
            }
            var result = NotchKaraokeResult(title: title, report: report, tally: tally, points: tally.total(score: score))
            if NotchKaraokeBest.isBeaten(self.best, by: result.points) {
                let best = NotchKaraokeBest(points: result.points, score: score, title: title, artist: artist, date: Date())
                self.best = best
                self.bestCover = NotchKaraokeBestStore.write(best, cover: cover.flatMap(NSImage.init(data:)) ?? shownCover)
                result.newBest = true
            }
            self.result = result
            self.phase = .finished
            NotchKaraokeStage.shared.celebrate(
                NotchKaraokeBurst(points: result.points, score: score, newBest: result.newBest,
                                  firework: NotchKaraokeFirework(stars: NotchKaraokeTally.stars(for: score),
                                                                 seed: UInt64(truncatingIfNeeded: title.hashValue &+ result.points))),
                for: NotchKaraokeSupport.pointsStay)
            NotchService.shared.karaokeChanged()
            // The next song may already be playing.
            self.startItself()
        }
    }

    /// Whether a picture of the voice is on screen to be moved.
    func watchMeter(_ watched: Bool) {
        meterWatched = watched
        recorder?.meter(watched)
        if !watched { meter.rest() }
    }

    /// The first of the singing landed, or the take was asked for: from here
    /// it is sung. Its words are fetched and hung under the island, and the
    /// Mac stays awake for it.
    private func engage() {
        guard isSinging, !engaged else { return }
        engaged = true
        joinedAt = clock.position(at: ProcessInfo.processInfo.systemUptime) ?? clock.elapsed
        // The last take's result makes way for this one's.
        if result != nil { result = nil }
        if trouble != nil { trouble = nil }
        if awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .idleDisplaySleepDisabled],
                                                          reason: "Singing along")
        }
        if let playback = NotchMusicService.shared.playback {
            NotchLyricsService.shared.update(playback: playback, visible: true)
        }
        if phase == .singing { NotchKaraokeStage.shared.setWords(true) }
        NotchService.shared.karaokeChanged()
    }

    private var canStart: Bool {
        NotchKaraokeSupport.isEnabled() && (phase == .idle || phase == .finished)
    }

    /// Leaves the page on its way in, saying why, where there is a why to say.
    private func refuse(_ trouble: Trouble?) {
        if phase != .idle { phase = .idle }
        if self.trouble != trouble { self.trouble = trouble }
    }

    private func begin(_ playback: NotchPlayback, auto: Bool) {
        take += 1
        let current = take
        let recorder = NotchKaraokeRecorder(clock: NotchKaraokeSupport.clock(for: playback), unasked: auto)
        recorder.onShown = { [weak self] trace in
            // A voice heard just before a pause is not shown through it.
            // Nor is one that was still on its way when the take was let go.
            guard let self, self.take == current, self.recorder != nil, self.meterWatched,
                  self.clock.playing else { return }
            self.meter.show(trace, at: ProcessInfo.processInfo.systemUptime)
        }
        recorder.onCounted = { [weak self] tally in
            guard let self, self.take == current, self.recorder != nil else { return }
            self.meter.count(tally)
            // The first of the singing to land says somebody is singing along.
            if tally.landed { self.engage() }
        }
        recorder.onEnded = { [weak self] in
            // A microphone that leaves mid-song, or a take as long as one may
            // be, ends with what was heard. One that leaves before the take
            // began never starts it.
            guard let self, self.take == current else { return }
            if self.phase == .starting { self.microphoneLost = true } else { self.finish() }
        }
        self.auto = auto
        // A take asked for is sung from its first note.
        engaged = !auto
        pausedOut = false
        songOver = false
        joinedAt = nil
        recorder.meter(meterWatched)
        self.recorder = recorder
        song = NotchKaraokeSupport.song(of: playback)
        lastSong = song
        artist = (playback.track.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        cover = playback.track.artworkData
        shownCover = NotchMusicService.shared.artwork
        clock = NotchKaraokeSupport.clock(for: playback)
        length = playback.duration
        readFailures = 0
        microphoneLost = false
        played = false
        // A take that may come to nothing leaves the last one's result be.
        if !auto, result != nil { result = nil }
        if trouble != nil { trouble = nil }
        phase = .starting
        // Nobody is kept awake for a take nobody may be singing.
        if engaged {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .idleDisplaySleepDisabled],
                                                          reason: "Singing along")
        }
        // Muting the microphone from here ends the take with what it heard.
        muteWatch = MicMuteService.shared.$isMuted.dropFirst().sink { [weak self] muted in
            guard muted, let self, self.take == current else { return }
            let starting = self.phase == .starting
            let asked = !self.auto
            self.finish()
            if starting, asked { self.trouble = .muted }
        }
        // A microphone that will not open is not waited on for ever.
        let limit = DispatchWorkItem { [weak self] in
            guard let self, self.take == current, self.phase == .starting else { return }
            let asked = !self.auto
            self.cancel()
            if asked { self.trouble = .microphone }
        }
        startEnd = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchKaraokeSupport.startLimit, execute: limit)
        NotchService.shared.karaokeChanged()
        // The words load for a take that is sung even with the lyrics page shut.
        if engaged { NotchLyricsService.shared.update(playback: playback, visible: true) }
        recorder.start { [weak self] started in
            guard let self, self.take == current, self.phase == .starting else { return }
            self.startEnd?.cancel()
            self.startEnd = nil
            let playback = NotchMusicService.shared.playback
            guard started, !self.microphoneLost, let playback else {
                let asked = !self.auto
                self.cancel()
                // A song that left meanwhile is no fault of the microphone's.
                if playback != nil, asked { self.trouble = .microphone }
                return
            }
            // The player may have moved on while the microphone opened. The
            // take is of the song that plays now, and so are its words, its
            // artist and its cover. What plays now may be nothing a take
            // would have started on by itself.
            if self.auto, !self.engaged, !NotchKaraokeSupport.startsItself(on: playback) { self.cancel(); return }
            self.song = NotchKaraokeSupport.song(of: playback)
            self.lastSong = self.song
            self.artist = (playback.track.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.cover = playback.track.artworkData
            self.shownCover = NotchMusicService.shared.artwork
            self.length = playback.duration
            if self.engaged { NotchLyricsService.shared.update(playback: playback, visible: true) }
            self.phase = .singing
            if self.engaged { NotchKaraokeStage.shared.setWords(true) }
            // Each later reading as the player gives it, and the one that
            // came while the microphone opened.
            self.playbackWatch = NotchMusicService.shared.$playback.dropFirst()
                .sink { [weak self] in self?.playbackChanged($0) }
            self.playbackChanged(playback)
        }
    }

    /// Gives back what a running take holds, the recorder aside, which its
    /// caller either stops or asks for the score.
    private func release() {
        playbackWatch = nil
        reader?.stop()
        reader = nil
        readerID = nil
        readRetry?.cancel()
        readRetry = nil
        pauseEnd?.cancel()
        pauseEnd = nil
        startEnd?.cancel()
        startEnd = nil
        muteWatch = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        recorder = nil
        song = nil
        cover = nil
        shownCover = nil
        meter.rest(forgetting: true)
        NotchKaraokeStage.shared.setWords(false)
        // No page asked for these words. One that is showing them asks again.
        // A take nobody sang never asked for any.
        if engaged { NotchLyricsService.shared.hide() }
        if engaged { engaged = false }
    }

    /// The player's next reading, heard before the island's pages hear it, so
    /// the words on hand are still those of the song that was being sung.
    private func playbackChanged(_ playback: NotchPlayback?) {
        guard phase == .singing, let song, let recorder else { return }
        // A take begun on a song that is stopped, or was just changed, has
        // nothing behind it to tell an ending by. A paused one is where it
        // was left.
        let position = played ? clock.position(at: ProcessInfo.processInfo.systemUptime) ?? clock.elapsed : nil
        guard let playback,
              !NotchKaraokeSupport.isOver(playback, song: song, position: position, duration: length) else {
            songOver = true
            finish()
            return
        }
        // A name that came late is the one the score is shown under, and a
        // cover that came late the one a best take is remembered by.
        if song.title.isEmpty {
            self.song = NotchKaraokeSupport.song(of: playback)
            lastSong = self.song
        }
        // The cover is the one the player shows for this song now: the one
        // a song starts with can still be the last song's.
        let named = (playback.track.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !named.isEmpty { artist = named }
        cover = playback.track.artworkData
        shownCover = NotchMusicService.shared.artwork
        length = NotchKaraokeSupport.length(length, after: playback, song: self.song ?? song, position: position)
        clock = NotchKaraokeSupport.clock(for: playback)
        if clock.playing { played = true }
        recorder.follow(clock)
        watchPause()
        readSong()
    }

    /// A song left paused ends its take in the end, and one that plays on
    /// calls that off.
    private func watchPause() {
        guard !clock.playing else {
            pauseEnd?.cancel()
            pauseEnd = nil
            return
        }
        // Nothing is heard of a paused song, and the meter says so.
        meter.rest()
        guard pauseEnd == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pausedOut = true
            self?.finish()
        }
        pauseEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchKaraokeSupport.pauseLimit, execute: work)
    }

    // MARK: - The song's own sound

    /// Reads the player's output for the notes to sing against. Without it,
    /// on an older macOS or with system audio recording refused, the take is
    /// still scored, against the scale. A refusal is only ever heard as
    /// silence, so a few failures in a row are all a take puts up with.
    private func readSong() {
        guard reader == nil, readRetry == nil, readFailures < NotchKaraokeSupport.readAttempts,
              NotchAudioLevelSupport.isSupported, clock.playing,
              let pid = song?.player, pid > 0, let recorder else { return }
        let id = UUID()
        readerID = id
        readerStarted = ProcessInfo.processInfo.systemUptime
        let ended: (NotchKaraokeSupport.ReadEnd) -> () -> Void = { end in
            return { [weak self] in DispatchQueue.main.async { self?.readingEnded(id, end) } }
        }
        let created = NotchAudioLevelReader(pid: pid, onLevels: { _ in }, onSilence: ended(.silent),
                                            onUnavailable: ended(.unavailable), onProcessesLeft: ended(.moved),
                                            onSound: { [weak recorder] samples, rate in
            recorder?.hearSong(samples, sampleRate: rate)
        })
        reader = created
        created.start()
    }

    private func readingEnded(_ id: UUID, _ end: NotchKaraokeSupport.ReadEnd) {
        guard readerID == id else { return }
        reader = nil
        readerID = nil
        readFailures = NotchKaraokeSupport.failures(
            readFailures, after: end, lasted: ProcessInfo.processInfo.systemUptime - readerStarted, playing: clock.playing)
        guard phase == .singing, recorder != nil else { return }
        // A moment for the player's sound to settle where it now is. Letting
        // the take go calls this off.
        let work = DispatchWorkItem { [weak self] in
            self?.readRetry = nil
            self?.readSong()
        }
        readRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchKaraokeSupport.readRetry, execute: work)
    }
}

/// Where the best take is kept between launches: its numbers and its song's
/// name in one small file, the song's cover in another beside it, both in
/// the app's own folder and readable by nobody else.
enum NotchKaraokeBestStore {
    /// The cover is kept no larger than it is ever shown.
    private static let coverSide: CGFloat = 256

    private static var folder: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("Karaoke", isDirectory: true)
    }

    static func read() -> (NotchKaraokeBest?, NSImage?) {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("best.json")),
              let best = try? JSONDecoder().decode(NotchKaraokeBest.self, from: data) else { return (nil, nil) }
        return (best, NSImage(contentsOf: folder.appendingPathComponent("cover.jpg")))
    }

    /// Keeps `best` and its cover, and gives back the cover as it was kept.
    @discardableResult static func write(_ best: NotchKaraokeBest, cover: NSImage?) -> NSImage? {
        guard let folder, PrivateFileStore.createDirectory(at: folder),
              let data = try? JSONEncoder().encode(best) else { return nil }
        PrivateFileStore.write(data, to: folder.appendingPathComponent("best.json"))
        let file = folder.appendingPathComponent("cover.jpg")
        guard let cover, let small = shrunk(cover), let jpeg = small.representation(using: .jpeg, properties: [.compressionFactor: 0.85]),
              PrivateFileStore.write(jpeg, to: file) else {
            // The last best take's cover is not this one's.
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return NSImage(data: jpeg)
    }

    private static func shrunk(_ image: NSImage) -> NSBitmapImageRep? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, coverSide / max(image.size.width, image.size.height))
        let size = NSSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        return rep
    }
}
