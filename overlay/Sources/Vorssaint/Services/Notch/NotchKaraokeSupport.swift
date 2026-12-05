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
    /// How long a microphone may take to open before the take is called off.
    static let startLimit = 8.0
    /// How long macOS's question about the microphone may wait for its answer
    /// and still start the take it was asked for.
    static let answerWait = 30.0
    /// How much longer than its stay a score may wait for the island to show
    /// it, behind the notice of the next song.
    static let scoreGrace = 6.0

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

    /// Whether the reading `next` ends a take of `song`: another song or
    /// none, this one stopped at its end, or this one started over. A pause,
    /// a seek and a late correction of the song's album or length all leave
    /// the take running. `position` is where the take last heard its song,
    /// nil until it has heard it play at all, and `duration` the song's
    /// length as the take knows it.
    static func isOver(_ next: NotchPlayback?, song: Song, position: Double?, duration: Double = 0) -> Bool {
        guard let next else { return true }
        let named = Self.song(of: next)
        guard song.isSame(as: named) else { return true }
        // A name that only resembles the song's belongs to another recording
        // when its length is another too.
        if named.title != song.title, !named.title.isEmpty, !song.title.isEmpty,
           duration > 0, next.duration > 0, abs(next.duration - duration) > 3 { return true }
        // A take yet to hear its song play is still waiting for it to.
        guard let position else { return false }
        if next.duration > 0, !next.isPlaying, next.elapsed >= next.duration - 2 { return true }
        let length = duration > 0 ? duration : next.duration
        return length > 0 && position >= length - 3 && next.elapsed < 3
    }

    /// The song's length as a take keeps it, `kept` until now: the player's
    /// once it says one, and its corrections after. A length that comes with
    /// another name, or with the song gone back behind where the take last
    /// heard it, may be the next recording's and is left alone.
    static func length(_ kept: Double, after next: NotchPlayback, song: Song, position: Double?) -> Double {
        guard next.duration > 0 else { return kept }
        guard kept > 0 else { return next.duration }
        let behind = position.map { next.elapsed < $0 - 1 } ?? false
        return Self.song(of: next).title == song.title && !behind ? next.duration : kept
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
