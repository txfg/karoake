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
    /// The last few seconds, which the page reads as it draws them. Not
    /// published: the picture is redrawn on its own clock.
    fileprivate(set) var trace = NotchKaraokeTrace()
    /// When the take was last heard, which is where a picture at rest stays.
    fileprivate(set) var heardAt = 0.0

    fileprivate func hear(_ glimpse: NotchKaraokeGlimpse, at time: Double) {
        trace.add(glimpse)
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
        if forgetting { trace.clear() }
    }
}

/// Sings along: hears the voice through the microphone while a song plays,
/// reads the song's own notes off its player, and says how it went when the
/// song is over. Off unless chosen, and listening only from Start to the
/// song's end. The song is read as it plays and never altered, and nothing
/// heard is stored or sent: a take is a list of pitches, dropped once scored.
final class NotchKaraokeService: ObservableObject {
    static let shared = NotchKaraokeService()

    enum Phase: Equatable { case idle, starting, singing, finished }
    /// Why the last press of Start began nothing.
    enum Trouble: Equatable { case microphone, muted, position }

    @Published private(set) var phase: Phase = .idle
    /// The last take's score, kept until the next take or the feature goes.
    @Published private(set) var result: NotchKaraokeResult?
    @Published private(set) var trouble: Trouble?
    let meter = NotchKaraokeMeter()

    /// A take is running or about to. The words stay loaded and the player
    /// stays read for as long, with or without a page showing either.
    var isSinging: Bool { phase == .starting || phase == .singing }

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
            return
        }
        wordsWatch = nil
        NotchLyricsService.shared.dropBorrowed()
        cancel()
        if phase != .idle { phase = .idle }
        if result != nil { result = nil }
        if trouble != nil { trouble = nil }
    }

    /// Lets a running take go without a score, and a score go from under the
    /// island. The score itself stays on its page. The island is told its
    /// song's player is free again, unless it is the island that asks.
    func cancel(telling: Bool = true) {
        take += 1
        let wasSinging = isSinging
        if wasSinging {
            recorder?.stop()
            release()
            phase = .idle
        }
        NotchKaraokeStage.shared.hide()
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
        guard canStart, let playback = NotchMusicService.shared.playback else { return }
        // Without a position there is no telling which line is being sung,
        // and a microphone muted from here would hear nobody.
        guard playback.hasPosition else { refuse(.position); return }
        guard !MicMuteService.shared.isMuted else { refuse(.muted); return }
        // Asked of macOS each time: the answer can change in System Settings
        // without this app ever coming to the front.
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            begin(playback)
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

    /// Ends the take and scores what was sung of it.
    func finish() {
        if phase == .starting { cancel(); return }
        guard phase == .singing, let recorder else { return }
        let current = take
        let title = song?.title ?? ""
        // The words are still this song's: asked for before anything lets them go.
        let lyrics = NotchLyricsService.shared
        // Words not yet lined up with this recording say nothing of when
        // a line was sung.
        let lines = lyrics.fitted
            ? NotchKaraokeSupport.lines(from: lyrics.lyrics, offset: lyrics.offset, duration: clock.duration) : []
        release()
        recorder.finish(lines: lines) { [weak self] report in
            guard let self, self.take == current, self.phase == .singing else { return }
            guard NotchKaraokeSupport.isEnabled() else { self.phase = .idle; return }
            self.result = NotchKaraokeResult(title: title, report: report)
            self.phase = .finished
            NotchKaraokeStage.shared.show(for: NotchKaraokeSupport.scoreStay)
            NotchService.shared.karaokeChanged()
        }
    }

    /// Whether a meter is on screen to be moved.
    func watchMeter(_ watched: Bool) {
        meterWatched = watched
        recorder?.meter(watched)
        if !watched { meter.rest() }
    }

    private var canStart: Bool {
        NotchKaraokeSupport.isEnabled() && (phase == .idle || phase == .finished)
    }

    /// Leaves the page on its way in, saying why, where there is a why to say.
    private func refuse(_ trouble: Trouble?) {
        if phase != .idle { phase = .idle }
        if self.trouble != trouble { self.trouble = trouble }
    }

    private func begin(_ playback: NotchPlayback) {
        take += 1
        let current = take
        let recorder = NotchKaraokeRecorder(clock: NotchKaraokeSupport.clock(for: playback))
        recorder.onHeard = { [weak self] glimpse in
            // A voice heard just before a pause is not shown through it.
            // Nor is one that was still on its way when the take was let go.
            guard let self, self.take == current, self.recorder != nil, self.meterWatched,
                  self.clock.playing else { return }
            self.meter.hear(glimpse, at: ProcessInfo.processInfo.systemUptime)
        }
        recorder.onEnded = { [weak self] in
            // A microphone that leaves mid-song, or a take as long as one may
            // be, ends with what was heard. One that leaves before the take
            // began never starts it.
            guard let self, self.take == current else { return }
            if self.phase == .starting { self.microphoneLost = true } else { self.finish() }
        }
        recorder.meter(meterWatched)
        self.recorder = recorder
        song = NotchKaraokeSupport.song(of: playback)
        clock = NotchKaraokeSupport.clock(for: playback)
        length = playback.duration
        readFailures = 0
        microphoneLost = false
        played = false
        result = nil
        trouble = nil
        phase = .starting
        awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .idleDisplaySleepDisabled],
                                                      reason: "Singing along")
        // Muting the microphone from here ends the take with what it heard.
        muteWatch = MicMuteService.shared.$isMuted.dropFirst().sink { [weak self] muted in
            guard muted, let self, self.take == current else { return }
            let starting = self.phase == .starting
            self.finish()
            if starting { self.trouble = .muted }
        }
        // A microphone that will not open is not waited on for ever.
        let limit = DispatchWorkItem { [weak self] in
            guard let self, self.take == current, self.phase == .starting else { return }
            self.cancel()
            self.trouble = .microphone
        }
        startEnd = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchKaraokeSupport.startLimit, execute: limit)
        NotchService.shared.karaokeChanged()
        // The words load for the take even with the lyrics page shut.
        NotchLyricsService.shared.update(playback: playback, visible: true)
        recorder.start { [weak self] started in
            guard let self, self.take == current, self.phase == .starting else { return }
            self.startEnd?.cancel()
            self.startEnd = nil
            let playback = NotchMusicService.shared.playback
            guard started, !self.microphoneLost, let playback else {
                self.cancel()
                // A song that left meanwhile is no fault of the microphone's.
                if playback != nil { self.trouble = .microphone }
                return
            }
            // The player may have moved on while the microphone opened. The
            // take is of the song that plays now, and so are its words.
            self.song = NotchKaraokeSupport.song(of: playback)
            self.length = playback.duration
            NotchLyricsService.shared.update(playback: playback, visible: true)
            self.phase = .singing
            NotchKaraokeStage.shared.show()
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
        meter.rest(forgetting: true)
        // No page asked for these words. One that is showing them asks again.
        NotchLyricsService.shared.hide()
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
            finish()
            return
        }
        // A name that came late is the one the score is shown under.
        if song.title.isEmpty { self.song = NotchKaraokeSupport.song(of: playback) }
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
        let work = DispatchWorkItem { [weak self] in self?.finish() }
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
