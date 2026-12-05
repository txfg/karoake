// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// Words for a video. The lyrics lookup takes a recording by its name and its
// length, and a music video has neither: it is named "Artist - Title
// (Official Video)" and runs longer than the song on the album. With karaoke
// on, a recording the lookup found nothing for is tried once more under the
// song's own name, and the album's words are taken for it. Where the lengths
// differ those words keep no time of their own: the listener lines them up.

extension NotchMusicIdentity {
    /// The same recording under another name.
    init(_ track: NotchMusicIdentity, title: String, artist: String) {
        self.title = title
        self.artist = artist
        album = track.album
        duration = track.duration
        bundle = track.bundle
        pid = track.pid
        itemIdentifier = track.itemIdentifier
    }
}

extension NotchLyricsSupport {
    /// The song `track` is a video of, or nil when its name is not a video's.
    static func videoSong(of track: NotchMusicIdentity) -> NotchMusicIdentity? {
        NotchKaraokeSupport.videoSong(title: track.title, artist: track.artist)
            .map { NotchMusicIdentity(track, title: $0.title, artist: $0.artist) }
    }

    /// The words a catalog search holds for `song`, and how far their
    /// recording's length is from the video's, in seconds: 0 for a recording
    /// of the video's own length, whose timing can be taken as it is. Any
    /// other has to bring timed lines to be worth borrowing.
    static func videoLyrics(in data: Data, for song: NotchMusicIdentity) -> (lyrics: NotchLyrics, slack: Double)? {
        if let own = bestLyrics(in: searchCandidates(data, for: song)) { return (own, 0) }
        let borrowed = searchCandidates(data, for: song, durationTolerance: NotchKaraokeSupport.videoSlack)
            .filter { !$0.lyrics.instrumental && !$0.lyrics.lines.isEmpty }
        guard let lyrics = bestLyrics(in: borrowed),
              let chosen = borrowed.first(where: { $0.lyrics == lyrics }) else { return nil }
        return (lyrics, chosen.distance)
    }
}
