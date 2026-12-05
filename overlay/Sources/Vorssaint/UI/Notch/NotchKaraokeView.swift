// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Karaoke on the music page, beside lyrics and the queue: a way to start,
/// the words while singing, and the score once the song is over.
struct NotchKaraokeView: View {
    @ObservedObject private var service = NotchKaraokeService.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var l10n = L10n.shared
    private var text: NotchKaraokeStrings { FeatureStrings.notchKaraoke(l10n.language) }

    var body: some View {
        Group {
            switch service.phase {
            case .starting, .singing:
                singing
            case .finished:
                if let result = service.result { NotchKaraokeResultView(result: result, again: service.start) }
            case .idle:
                if permissions.microphone == .denied {
                    NotchEmptyView(symbol: "mic.slash", message: text.needsMicrophone) {
                        NotchPillButton(title: text.openSettings, prominent: true,
                                        action: permissions.openMicrophoneSettings)
                    }
                } else {
                    NotchEmptyView(symbol: symbol, message: message) {
                        NotchPillButton(title: text.start, prominent: true, action: service.start)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // An answer given in System Settings is read here, not only when the
        // app next comes to the front.
        .onAppear { permissions.refreshMicrophonePermission() }
    }

    /// Why the last press began nothing, or the invitation to press.
    private var message: String {
        switch service.trouble {
        case .microphone: return text.microphoneFailed
        case .muted: return l10n.s.micMutedHUD
        case .position: return FeatureStrings.notchMusicExtras(l10n.language).noPosition
        case nil: return text.ready
        }
    }

    private var symbol: String {
        switch service.trouble {
        case .microphone: return "exclamationmark.triangle"
        case .muted: return "mic.slash"
        case .position, nil: return "music.mic"
        }
    }

    private var singing: some View {
        VStack(spacing: 12) {
            NotchKaraokeLyrics(missing: NotchLyricsSupport.isEnabled() ? text.noLyrics : text.lyricsOff)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 10) {
                NotchKaraokeMeterView(meter: service.meter)
                    .accessibilityLabel(text.listening)
                Spacer(minLength: 0)
                NotchPillButton(title: text.finish, prominent: true, action: service.finish)
            }
        }
        .padding(.top, 6)
        // The meter is only moved while it is here to be seen.
        .onAppear { service.watchMeter(true) }
        .onDisappear { service.watchMeter(false) }
    }
}

/// The words while singing with the island open, or why there are none to
/// follow: the song has none, lyrics are switched off, or nobody has yet
/// agreed to look them up, which is asked here as the lyrics page asks it.
private struct NotchKaraokeLyrics: View {
    let missing: String
    @ObservedObject private var lyrics = NotchLyricsService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchLyricsOnline) private var online = false

    var body: some View {
        if let words = lyrics.lyrics, !words.instrumental, !words.lines.isEmpty {
            NotchKaraokeVerses()
        } else if lyrics.state == .loading {
            ProgressView().controlSize(.small)
        } else if lyrics.state == .consent {
            let extras = FeatureStrings.notchMusicExtras(l10n.language)
            VStack(spacing: 8) {
                note(extras.onlineHint).font(.caption)
                NotchPillButton(title: extras.online) { online = true }
            }
            .onChange(of: online) {
                lyrics.update(playback: NotchMusicService.shared.playback, visible: true)
            }
        } else {
            note(missing).font(.callout)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The voice as the microphone hears it: a bar that fills with its level,
/// and lights up while it holds a note.
private struct NotchKaraokeMeterView: View {
    @ObservedObject var meter: NotchKaraokeMeter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "mic.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(meter.voiced ? 1 : 0.45))
            Capsule()
                .fill(.white.opacity(0.14))
                .frame(width: 96, height: 4)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(meter.voiced ? 0.95 : 0.5))
                        .frame(width: max(4, 96 * meter.level), height: 4)
                }
        }
        .animation(reduceMotion ? nil : .linear(duration: 0.1), value: meter.level)
        .accessibilityElement(children: .ignore)
    }
}

/// How a take went: the score, its four parts, and the few remarks it earned.
private struct NotchKaraokeResultView: View {
    let result: NotchKaraokeResult
    let again: () -> Void
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let text = FeatureStrings.notchKaraoke(l10n.language)
        let remarks = NotchKaraokeFeedback.bullets(for: result.report, strings: text)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                if let score = result.report.score {
                    VStack(spacing: 0) {
                        Text("\(score)")
                            .font(.system(size: 28, weight: .light))
                            .monospacedDigit()
                        Text(text.score).font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(text.score) \(score)")
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                        let parts = NotchKaraokeSupport.parts(of: result.report, strings: text)
                        ForEach(0..<2, id: \.self) { row in
                            GridRow {
                                ForEach(0..<2, id: \.self) { column in
                                    let part = parts[row * 2 + column]
                                    Text(part.title).foregroundStyle(.secondary)
                                    Text(part.value.map { "\($0)" } ?? "–").monospacedDigit()
                                }
                            }
                        }
                    }
                    .font(.caption)
                }
                Spacer(minLength: 0)
                NotchPillButton(title: text.again, prominent: true, action: again)
            }
            if !result.title.isEmpty {
                Text(result.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(remarks, id: \.self) { remark in
                        Text(remark)
                            .font(.system(size: 13, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .notchScrollEdgeFade()
        }
        .padding(.top, 6)
    }
}
