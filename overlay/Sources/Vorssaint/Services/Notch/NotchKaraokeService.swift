// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// The voice's level while a take runs. Apart from the service, so that a
/// meter moving ten times a second redraws only itself.
final class NotchKaraokeMeter: ObservableObject {
    @Published fileprivate(set) var level = 0.0
    @Published fileprivate(set) var voiced = false
}

/// Sings along: hears the voice through the microphone while a song plays,
/// reads the song's own notes off its player, and says how it went when the
/// song is over. Off unless chosen, and listening only from Start to the
/// song's end. The song is read as it plays and never altered, and nothing
/// heard is stored or sent: a take is a list of pitches, dropped once scored.
final class NotchKaraokeService: ObservableObject {
    static let shared = NotchKaraokeService()

    enum Phase: Equatable { case idle, starting, singing, finished }

    @Published private(set) var phase: Phase = .idle
    /// The last take's score, kept until the next take or the feature goes.
    @Published private(set) var result: NotchKaraokeResult?
    /// The microphone was allowed and still would not open.
    @Published private(set) var microphoneFailed = false
    let meter = NotchKaraokeMeter()

    /// A take is running or about to. The words stay loaded and the player
    /// stays read for as long, with or without a page showing either.
    var isSinging: Bool { phase == .starting || phase == .singing }

    private var recorder: NotchKaraokeRecorder?
    private var song: NotchKaraokeSupport.Song?
    private var clock = NotchKaraokeClock()
    private var playbackWatch: AnyCancellable?
    private var reader: NotchAudioLevelReader?
    private var readerID: UUID?
    private var readAttempts = 0
    /// Names the take in hand, so one that was let go answers nobody.
    private var take = 0

    private init() {}

    func syncWithPreferences() {
        guard !NotchKaraokeSupport.isEnabled() else { return }
        cancel()
        if result != nil { result = nil }
        if microphoneFailed { microphoneFailed = false }
    }

    /// Lets a take go without a score, and a score go from under the island.
    func cancel() {
        take += 1
        let wasSinging = isSinging
        if wasSinging {
            recorder?.stop()
            release()
        }
        NotchKaraokeStage.shared.hide()
        if phase != .idle { phase = .idle }
        if wasSinging { NotchService.shared.karaokeChanged() }
    }

    /// Starts a take of the song that is playing. macOS is asked for the
    /// microphone the first time, and a refusal is left for the page to show.
    func start() {
        guard canStart, let playback = NotchMusicService.shared.playback else { return }
        switch Permissions.shared.microphone {
        case .granted:
            begin(playback)
        case .denied:
            break
        case .undetermined, .unknown:
            Permissions.shared.requestMicrophone { [weak self] granted in
                guard granted, let self, self.canStart, let playback = NotchMusicService.shared.playback else { return }
                self.begin(playback)
            }
        }
    }

    /// Ends the take and scores what was sung of it.
    func finish() {
        guard phase == .singing, let recorder else { return }
        let current = take
        let title = song?.title ?? ""
        // The words are still this song's: asked for before anything lets them go.
        let lyrics = NotchLyricsService.shared
        let lines = NotchKaraokeSupport.lines(from: lyrics.lyrics, offset: lyrics.offset, duration: clock.duration)
        release()
        recorder.finish(lines: lines) { [weak self] report in
            guard let self, self.take == current, self.phase == .singing else { return }
            self.result = NotchKaraokeResult(title: title, report: report)
            self.phase = .finished
            NotchKaraokeStage.shared.show(for: NotchKaraokeSupport.scoreStay)
            NotchService.shared.karaokeChanged()
        }
    }

    private var canStart: Bool {
        NotchKaraokeSupport.isEnabled() && (phase == .idle || phase == .finished)
    }

    private func begin(_ playback: NotchPlayback) {
        take += 1
        let current = take
        let recorder = NotchKaraokeRecorder(clock: NotchKaraokeSupport.clock(for: playback))
        recorder.onLevel = { [weak self] level, voiced in
            guard let self, self.take == current else { return }
            self.meter.level = level
            if self.meter.voiced != voiced { self.meter.voiced = voiced }
        }
        recorder.onUnavailable = { [weak self] in
            // A microphone that leaves mid-song ends the take with what it heard.
            guard let self, self.take == current else { return }
            self.finish()
        }
        self.recorder = recorder
        song = NotchKaraokeSupport.song(of: playback)
        clock = NotchKaraokeSupport.clock(for: playback)
        readAttempts = 0
        result = nil
        microphoneFailed = false
        phase = .starting
        NotchService.shared.karaokeChanged()
        // The words load for the take even with the lyrics page shut.
        NotchLyricsService.shared.update(playback: playback, visible: true)
        recorder.start { [weak self] started in
            guard let self, self.take == current, self.phase == .starting else { return }
            guard started else {
                self.cancel()
                self.microphoneFailed = true
                return
            }
            self.phase = .singing
            NotchKaraokeStage.shared.show()
            // Each later reading as the player gives it, and the one that
            // came while the microphone opened.
            self.playbackWatch = NotchMusicService.shared.$playback.dropFirst()
                .sink { [weak self] in self?.playbackChanged($0) }
            self.playbackChanged(NotchMusicService.shared.playback)
        }
    }

    /// Gives back what a running take holds, the recorder aside, which its
    /// caller either stops or asks for the score.
    private func release() {
        playbackWatch = nil
        reader?.stop()
        reader = nil
        readerID = nil
        recorder = nil
        song = nil
        meter.level = 0
        meter.voiced = false
        // No page asked for these words. One that is showing them asks again.
        NotchLyricsService.shared.hide()
    }

    /// The player's next reading, heard before the island's pages hear it, so
    /// the words on hand are still those of the song that was being sung.
    private func playbackChanged(_ playback: NotchPlayback?) {
        guard phase == .singing, let song, let recorder else { return }
        let position = clock.position(at: ProcessInfo.processInfo.systemUptime)
        guard let playback, !NotchKaraokeSupport.isOver(playback, song: song, position: position) else {
            finish()
            return
        }
        clock = NotchKaraokeSupport.clock(for: playback)
        recorder.follow(clock)
        readSong(of: playback)
    }

    // MARK: - The song's own sound

    /// Reads the player's output for the notes to sing against. Without it,
    /// on an older macOS or with system audio recording refused, the take is
    /// still scored, against the scale. A refusal is only ever heard as
    /// silence, so a few tries are all a take makes.
    private func readSong(of playback: NotchPlayback) {
        guard reader == nil, readAttempts < NotchKaraokeSupport.readAttempts,
              NotchAudioLevelSupport.isSupported, playback.isPlaying,
              let pid = playback.track.appPID, pid > 0, let recorder else { return }
        readAttempts += 1
        let id = UUID()
        readerID = id
        let ended: (Bool) -> () -> Void = { silent in
            return { [weak self] in DispatchQueue.main.async { self?.readingEnded(id, silent: silent) } }
        }
        let created = NotchAudioLevelReader(pid: pid, onLevels: { _ in }, onSilence: ended(true),
                                            onUnavailable: ended(false), onProcessesLeft: ended(false),
                                            onSound: { [weak recorder] samples, rate in
            recorder?.hearSong(samples, sampleRate: rate)
        })
        reader = created
        created.start()
    }

    private func readingEnded(_ id: UUID, silent: Bool) {
        guard readerID == id else { return }
        reader = nil
        readerID = nil
        // A paused song is silent whoever listens, so that try does not count.
        if silent, !clock.playing { readAttempts -= 1 }
        if phase == .singing, let playback = NotchMusicService.shared.playback { readSong(of: playback) }
    }
}
