// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A take once it is over: the song it was of, and how it went.
struct NotchKaraokeResult: Equatable {
    let title: String
    let report: NotchKaraokeReport
}

/// What karaoke decides without a microphone in hand, so the tests can ask.
enum NotchKaraokeSupport {
    /// How long a finished take's score stays under the island.
    static let scoreStay = 8.0
    /// How many times one take asks to read its song's sound: a browser moves
    /// its sound between processes, and macOS answers a first request for
    /// system audio with a prompt that may take a while to be read.
    static let readAttempts = 4
    /// How long a failed reading waits before the next is tried.
    static let readRetry = 1.0
    /// A reading that lasted this long heard its song: longer than one is
    /// left to wait for a first sound.
    static let readSettled = 10.0
    /// How long a take waits on a paused song before it ends by itself, so
    /// the microphone is never held for a song nobody is singing.
    static let pauseLimit = 60.0

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults) && AppFeature.notchKaraoke.isAvailable(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchKaraokeEnabled)
            && NotchSupport.modules(in: defaults).contains(.music)
    }

    /// The song a take belongs to: its name, and the player it plays in.
    struct Song: Equatable {
        let title: String
        let player: Int32?

        /// Whether `other` is this song as its player names it now. A browser
        /// says a song's name late, and then with or without its site's name
        /// after it, so a name yet to come and one that only grew or shrank
        /// are still the same song.
        func isSame(as other: Song) -> Bool {
            guard player == other.player else { return false }
            return title.isEmpty || other.title.isEmpty || title.hasPrefix(other.title) || other.title.hasPrefix(title)
        }
    }

    static func song(of playback: NotchPlayback) -> Song {
        Song(title: (playback.track.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
             player: playback.track.appPID)
    }

    /// Whether the reading `next` ends a take of `song` last heard at
    /// `position`: another song or none, this one stopped at its end, or
    /// this one started over. A pause, a seek and a late correction of the
    /// song's album or length all leave the take running.
    static func isOver(_ next: NotchPlayback?, song: Song, position: Double?) -> Bool {
        guard let next, song.isSame(as: Self.song(of: next)) else { return true }
        guard next.duration > 0 else { return false }
        if !next.isPlaying, next.elapsed >= next.duration - 2 { return true }
        if let position, position >= next.duration - 3, next.elapsed < 3 { return true }
        return false
    }

    /// How a reading of the song's sound came to its end.
    enum ReadEnd { case silent, unavailable, moved }

    /// How many readings in a row have failed, `failed` of them before one
    /// that lasted `lasted` seconds ended. A browser moving its sound to
    /// another process failed nothing, and a paused song is silent whoever
    /// listens.
    static func failures(_ failed: Int, after end: ReadEnd, lasted: Double, playing: Bool) -> Int {
        let failed = lasted >= readSettled ? 0 : failed
        switch end {
        case .moved: return failed
        case .silent: return playing ? failed + 1 : failed
        case .unavailable: return failed + 1
        }
    }

    /// The player's reading as a clock on the system's uptime, which the
    /// microphone's buffers and the song's sound are stamped with.
    static func clock(for playback: NotchPlayback, now: Date = Date(),
                      uptime: Double = ProcessInfo.processInfo.systemUptime) -> NotchKaraokeClock {
        NotchKaraokeClock(elapsed: playback.elapsed, rate: playback.rate, duration: playback.duration,
                          readAt: uptime - now.timeIntervalSince(playback.sampledAt),
                          playing: playback.isPlaying && playback.hasPosition)
    }

    static func lines(from lyrics: NotchLyrics?, offset: Double, duration: Double) -> [NotchKaraokeLine] {
        guard let lyrics, !lyrics.instrumental else { return [] }
        return NotchKaraokeLine.lines(timed: lyrics.lines.map { ($0.time, $0.text) }, offset: offset, duration: duration)
    }

    /// The line being sung and the one to sing next. Before the first line
    /// there is only the next, and a break in the words reads as a note.
    static func verses(of lyrics: NotchLyrics, at position: Double, offset: Double) -> (now: String?, next: String?) {
        let active = lyrics.activeIndex(at: position, offset: offset)
        let now = active.map { lyrics.lines[$0].text.isEmpty ? "♪" : lyrics.lines[$0].text }
        let next = lyrics.lines[((active ?? -1) + 1)...].first { !$0.text.isEmpty }?.text
        return (now, next)
    }

    /// The four parts of a score in the order a result shows them.
    static func parts(of report: NotchKaraokeReport, strings: NotchKaraokeStrings) -> [(title: String, value: Int?)] {
        [(strings.pitch, report.pitch), (strings.timing, report.timing),
         (strings.lines, report.lines), (strings.steadiness, report.steadiness)]
    }
}
