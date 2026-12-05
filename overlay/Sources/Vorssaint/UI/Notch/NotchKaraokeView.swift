// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Karaoke on the music page, beside lyrics and the queue: a way to start,
/// the words while singing, and the score once the song is over.
struct NotchKaraokeView: View {
    @ObservedObject private var service = NotchKaraokeService.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        // The picture of the voice gives way first where the page is short,
        // and is left out where motion is to be spared: it only ever moves.
        ViewThatFits(in: .vertical) {
            if !reduceMotion { singing(pictured: true) }
            singing(pictured: false)
        }
        .padding(.top, 6)
        // The voice is only followed while it is here to be seen.
        .onAppear { service.watchMeter(true) }
        .onDisappear { service.watchMeter(false) }
    }

    private func singing(pictured: Bool) -> some View {
        VStack(spacing: 10) {
            // Beside the picture the words keep one height, a verse over the
            // next, so that the picture does not come and go with them.
            NotchKaraokeLyrics(missing: NotchLyricsSupport.isEnabled() ? text.noLyrics : text.lyricsOff)
                .frame(maxWidth: .infinity, minHeight: pictured ? 54 : nil, maxHeight: pictured ? nil : .infinity)
            if pictured {
                NotchKaraokeLaneView(meter: service.meter)
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
            }
            HStack(spacing: 10) {
                NotchKaraokeMeterView(meter: service.meter, text: text)
                Spacer(minLength: 0)
                NotchPillButton(title: text.finish, prominent: true, action: service.finish)
            }
        }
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
    private var text: NotchKaraokeStrings { FeatureStrings.notchKaraoke(l10n.language) }

    var body: some View {
        if let words = lyrics.lyrics, !words.instrumental, !words.lines.isEmpty {
            if lyrics.fitted { NotchKaraokeVerses() } else { note(text.videoHint).font(.callout) }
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

/// The voice against the note it is nearest, as a tuner shows it: the mark
/// in the middle is the song's note, and the dot is the voice, left of it
/// when flat and right of it when sharp. There is no dot without a voice.
private struct NotchKaraokeMeterView: View {
    @ObservedObject var meter: NotchKaraokeMeter
    let text: NotchKaraokeStrings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let width: CGFloat = 96

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "mic.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(meter.voiced ? 1 : 0.45))
            Capsule()
                .fill(.white.opacity(0.14))
                .frame(width: Self.width, height: 4)
                .overlay {
                    Capsule().fill(.white.opacity(0.45)).frame(width: 2, height: 10)
                }
                .overlay {
                    Circle()
                        .fill(meter.on ? Color.white : Color.orange)
                        .frame(width: 8, height: 8)
                        // A semitone either way reaches the ends.
                        .offset(x: (Self.width / 2 - 4) * CGFloat(min(1, max(-1, meter.lean / 100))))
                        .opacity(meter.voiced ? 1 : 0)
                }
        }
        .animation(reduceMotion ? nil : .linear(duration: 0.08), value: meter.lean)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.listening)
        .accessibilityValue(spoken)
    }

    /// The dot in words, for whoever cannot see it: said only off the note.
    private var spoken: String {
        guard meter.voiced, !meter.on else { return "" }
        return String(format: meter.lean < 0 ? text.feedbackFlat : text.feedbackSharp, Int(abs(meter.lean)))
    }
}

/// The last few seconds of the take, moving from right to left as they are
/// sung: the notes the song sounded as bars, and the voice as a line over
/// them, white while it is on one of them. The newest moment is at the right
/// edge. The song is only known as it plays, so nothing is drawn ahead of it.
private struct NotchKaraokeLaneView: View {
    /// Watched for whether the take is being heard. The picture itself is
    /// read as it is drawn, on the timeline's clock, which stops with the song.
    @ObservedObject var meter: NotchKaraokeMeter

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !meter.moving)) { timeline in
            Canvas { context, size in
                // Named so that each tick of the timeline draws again.
                _ = timeline.date
                Self.draw(meter.trace, at: meter.moving ? ProcessInfo.processInfo.systemUptime : meter.heardAt,
                          in: &context, size: size)
            }
        }
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private static func draw(_ trace: NotchKaraokeTrace, at now: Double, in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let perSecond = size.width / CGFloat(NotchKaraokeTrace.span)
        let perNote = size.height / CGFloat(2 * NotchKaraokeTrace.reach)
        let top = trace.centre + NotchKaraokeTrace.reach
        func x(_ time: Double) -> CGFloat { size.width - CGFloat(now - time) * perSecond }
        func y(_ note: Float) -> CGFloat { CGFloat(top - note) * perNote }

        for bar in trace.bars {
            let start = max(0, x(bar.start))
            let end = min(size.width, x(bar.end))
            guard end - start >= 1 else { continue }
            let shade = Color.white.opacity(0.1 + 0.1 * Double(bar.strength))
            let rect = CGRect(x: start, y: y(trace.note(for: bar.cents)) - 3, width: end - start, height: 6)
            context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(shade))
        }

        // One line for the notes that are on the song's and one for the rest,
        // each broken where the voice stopped or leapt.
        var on = Path()
        var off = Path()
        var last: NotchKaraokeTrace.Point?
        // The voice is drawn in the picture's one octave, as the song's
        // notes are, and the line is broken where it steps over the edge.
        for point in trace.voice {
            let height = trace.place(point.note)
            let place = CGPoint(x: x(point.time), y: y(height))
            if let last, NotchKaraokeTrace.carries(last, point),
               abs(trace.place(last.note) - height) < NotchKaraokeTrace.carried.semitones {
                let from = CGPoint(x: x(last.time), y: y(trace.place(last.note)))
                if point.on {
                    on.move(to: from)
                    on.addLine(to: place)
                } else {
                    off.move(to: from)
                    off.addLine(to: place)
                }
            } else {
                let dot = CGRect(x: place.x - 1.2, y: place.y - 1.2, width: 2.4, height: 2.4)
                if point.on { on.addEllipse(in: dot) } else { off.addEllipse(in: dot) }
            }
            last = point
        }
        // Off the note is thinner as well as orange, for eyes that tell
        // the two colours apart poorly.
        context.stroke(off, with: .color(Color.orange), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        context.stroke(on, with: .color(Color.white), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
        if let latest = trace.latest(at: now) {
            let dot = CGRect(x: x(latest.time) - 4, y: y(trace.place(latest.note)) - 4, width: 8, height: 8)
            context.fill(Path(ellipseIn: dot), with: .color(latest.on ? Color.white : Color.orange))
        }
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
