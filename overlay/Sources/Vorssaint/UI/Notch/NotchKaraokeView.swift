// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Karaoke on the music page, beside lyrics and the queue: a way to start,
/// the words while singing, and the score once the song is over.
struct NotchKaraokeView: View {
    /// A way to shut the page, where the player's own button is out of sight.
    var close: (() -> Void)?
    @ObservedObject private var service = NotchKaraokeService.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var text: NotchKaraokeStrings { FeatureStrings.notchKaraoke(l10n.language) }

    var body: some View {
        Group {
            // A take that began by itself shows nothing until it is sung:
            // the last result stays, or the invitation to sing, which is
            // also where a press that began nothing says why.
            if service.scoring || (service.isSinging && service.engaged) {
                singing
            } else if let result = service.result, service.trouble == nil, permissions.microphone != .denied {
                NotchKaraokeResultView(result: result, best: service.best, again: service.start, close: close)
            } else {
                if permissions.microphone == .denied {
                    NotchEmptyView(symbol: "mic.slash", message: text.needsMicrophone) {
                        HStack(spacing: 8) {
                            NotchPillButton(title: text.openSettings, prominent: true,
                                            action: permissions.openMicrophoneSettings)
                            closeButton
                        }
                    }
                } else {
                    // The best take is shown where there is room under the
                    // invitation for it.
                    ViewThatFits(in: .vertical) {
                        if let best = service.best {
                            VStack(spacing: 0) {
                                invitation
                                NotchKaraokeBestView(best: best, cover: service.bestCover, text: text)
                            }
                        }
                        invitation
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

    private var invitation: some View {
        NotchEmptyView(symbol: symbol, message: message) {
            HStack(spacing: 8) {
                NotchPillButton(title: text.start, prominent: true, action: service.start)
                closeButton
            }
        }
    }

    @ViewBuilder private var closeButton: some View {
        if let close { NotchIconButton(symbol: "xmark", title: l10n.s.menuClose, action: close) }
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
            singing(pictured: false, counted: false)
        }
        .padding(.top, 6)
        // The voice is only followed while it is here to be seen.
        .onAppear { service.watchMeter(true) }
        .onDisappear { service.watchMeter(false) }
    }

    private func singing(pictured: Bool, counted: Bool = true) -> some View {
        VStack(spacing: 10) {
            // Beside the picture the words keep one height, a verse over the
            // next, so that the picture does not come and go with them.
            NotchKaraokeLyrics(missing: NotchLyricsSupport.isEnabled() ? text.noLyrics : text.lyricsOff)
                .frame(maxWidth: .infinity, minHeight: pictured ? 54 : nil, maxHeight: pictured ? nil : .infinity)
            if pictured {
                // The count sits over the oldest of the picture, clear of
                // where the voice is drawn as it is sung.
                NotchKaraokeLaneView(meter: service.meter)
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        // On a plate, so the picture under it does not run
                        // through the numbers.
                        NotchKaraokeCount(meter: service.meter, text: text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.5), in: Capsule())
                            .padding(5)
                    }
            } else if counted {
                // Without the picture the count has a row to itself.
                NotchKaraokeCount(meter: service.meter, text: text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                NotchKaraokeMeterView(meter: service.meter, text: text)
                Spacer(minLength: 0)
                NotchPillButton(title: text.finish, prominent: true, action: service.finish)
                closeButton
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

/// The take's count as it is sung: how the last stretch landed, how many
/// have landed in a row and what that multiplies the next by, and the points
/// so far.
struct NotchKaraokeCount: View {
    @ObservedObject var meter: NotchKaraokeMeter
    let text: NotchKaraokeStrings
    /// On a plate of the island's black, for under the island. Nothing is
    /// shown there until there is something to count.
    var plated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if plated {
            if meter.tally.judged > 0 {
                row.padding(.horizontal, 12).padding(.vertical, 5).background(.black, in: Capsule())
            }
        } else {
            row
        }
    }

    private var row: some View {
        let tally = meter.tally
        return HStack(spacing: 7) {
            if let hit = tally.last {
                Text(NotchKaraokeSupport.word(for: hit, strings: text))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Self.colour(hit))
                    // Each call is a new word, so the same one twice pops
                    // twice, more quietly out on the desktop than on the page.
                    .id(tally.judged)
                    .transition(reduceMotion ? .opacity : .scale(scale: plated ? 1.3 : 1.7).combined(with: .opacity))
            }
            if tally.combo > 1 {
                Text("\(tally.combo) \(text.combo)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
            }
            if tally.multiplier > 1 {
                Text("×\(tally.multiplier)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Self.heat(tally.multiplier))
                    .padding(.horizontal, 5)
                    .background(Color.yellow.opacity(0.18), in: Capsule())
            }
            Text(tally.points.formatted())
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(tally.points)))
        }
        .lineLimit(1)
        .fixedSize()
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.58), value: tally.judged)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.points)
        .accessibilityValue(tally.points.formatted())
    }

    static func colour(_ hit: NotchKaraokeHit) -> Color {
        switch hit {
        case .perfect: return .yellow
        case .great: return .green
        case .good: return .cyan
        case .miss: return Color.white.opacity(0.4)
        }
    }

    /// A combo's multiplier brightens as it grows.
    private static func heat(_ multiplier: Int) -> Color {
        Color.yellow.opacity(multiplier >= 4 ? 1 : multiplier == 3 ? 0.85 : 0.7)
    }
}

/// The last few seconds of the take, moving from right to left as they are
/// sung. The bars are the notes the song sounded, the brightest of them the
/// one it sounded loudest, which is the tune more often than not, and an
/// arrow at the right edge points at that one now: it is the note to sing.
/// The voice is the line over them, white while it is on one of the song's
/// notes, and the stretch of a bar it was sung on is left lit in gold. The
/// newest moment is at the right edge. The song is only known as it plays,
/// so nothing is drawn ahead of it.
private struct NotchKaraokeLaneView: View {
    /// Watched for whether the take is being heard. The picture itself is
    /// read as it is drawn, on the timeline's clock, which stops with the song.
    @ObservedObject var meter: NotchKaraokeMeter

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !meter.moving)) { timeline in
            Canvas { context, size in
                // Named so that each tick of the timeline draws again.
                _ = timeline.date
                Self.draw(meter.trace, combo: meter.tally.combo,
                          at: meter.moving ? ProcessInfo.processInfo.systemUptime : meter.heardAt,
                          in: &context, size: size)
            }
        }
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private static let gold = Color.yellow

    private static func draw(_ trace: NotchKaraokeTrace, combo: Int, at now: Double,
                             in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let perSecond = size.width / CGFloat(NotchKaraokeTrace.span)
        let perNote = size.height / CGFloat(2 * NotchKaraokeTrace.reach)
        let top = trace.centre + NotchKaraokeTrace.reach
        func x(_ time: Double) -> CGFloat { size.width - CGFloat(now - time) * perSecond }
        func y(_ note: Float) -> CGFloat { CGFloat(top - note) * perNote }

        // The note to sing stands out from the ones sounding with it.
        var aim: CGFloat?
        for bar in trace.bars {
            let start = max(0, x(bar.start))
            let end = min(size.width, x(bar.end))
            guard end - start >= 1 else { continue }
            let height: CGFloat = bar.leads ? 8 : 4
            let shade = Color.white.opacity(bar.leads ? 0.34 : 0.07 + 0.06 * Double(bar.strength))
            let middle = y(trace.note(for: bar.cents))
            let rect = CGRect(x: start, y: middle - height / 2, width: end - start, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: height / 2), with: .color(shade))
            if bar.leads, now - bar.end < 0.3 { aim = middle }
        }
        if let aim {
            var arrow = Path()
            // Larger than the voice's dot, which is drawn over it on the note.
            arrow.move(to: CGPoint(x: size.width - 1, y: aim - 7))
            arrow.addLine(to: CGPoint(x: size.width - 11, y: aim))
            arrow.addLine(to: CGPoint(x: size.width - 1, y: aim + 7))
            arrow.closeSubpath()
            context.fill(arrow, with: .color(Color.white.opacity(0.9)))
        }

        // Where the voice was on a note, that stretch of the note is lit.
        var lit = Path()
        var before: NotchKaraokeTrace.Point?
        for point in trace.voice {
            if point.on, let before, before.on, NotchKaraokeTrace.carries(before, point) {
                let from = trace.place(before.note - before.lean / 100)
                let to = trace.place(point.note - point.lean / 100)
                if abs(from - to) < 0.5 {
                    lit.move(to: CGPoint(x: x(before.time), y: y(from)))
                    lit.addLine(to: CGPoint(x: x(point.time), y: y(to)))
                }
            }
            before = point
        }
        context.stroke(lit, with: .color(gold.opacity(0.55)), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))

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
        guard let latest = trace.latest(at: now) else { return }
        let head = CGPoint(x: x(latest.time), y: y(trace.place(latest.note)))
        let dot = CGRect(x: head.x - 4, y: head.y - 4, width: 8, height: 8)
        context.fill(Path(ellipseIn: dot), with: .color(latest.on ? Color.white : Color.orange))
        // A run of notes that landed throws sparks off the voice, more of
        // them the longer it holds.
        guard latest.on, combo >= 5 else { return }
        var sparks = Path()
        for spark in 0..<(combo >= 30 ? 6 : combo >= 15 ? 4 : 2) {
            // Each drifts back from the voice and fades, then starts over.
            let turn = now * 1.6 + Double(spark) * 0.37
            let age = turn - turn.rounded(.down)
            let seed = Double(spark) * 2.4 + turn.rounded(.down) * 1.7
            let centre = CGPoint(x: head.x - 6 - CGFloat(age) * 26, y: head.y + CGFloat(sin(seed)) * 9)
            let arm = 3.4 * CGFloat(1 - age)
            sparks.move(to: CGPoint(x: centre.x - arm, y: centre.y))
            sparks.addLine(to: CGPoint(x: centre.x + arm, y: centre.y))
            sparks.move(to: CGPoint(x: centre.x, y: centre.y - arm))
            sparks.addLine(to: CGPoint(x: centre.x, y: centre.y + arm))
        }
        context.stroke(sparks, with: .color(gold), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
    }
}

/// The best take there has been, under the invitation to sing: its song's
/// cover, the song, and its points.
private struct NotchKaraokeBestView: View {
    let best: NotchKaraokeBest
    let cover: NSImage?
    let text: NotchKaraokeStrings

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let cover {
                    Image(nsImage: cover).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "crown.fill").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(width: 26, height: 26)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(text.best).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Text(best.artist.isEmpty ? best.title : "\(best.title) · \(best.artist)")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 1) {
                Text(best.points.formatted()).font(.system(size: 13, weight: .bold)).monospacedDigit()
                NotchKaraokeStars(lit: best.stars, size: 7)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text.best): \(best.title), \(text.points) \(best.points)")
    }
}

/// How a take went: its points and stars, the score with its four parts,
/// how its stretches landed, and the few remarks it earned.
private struct NotchKaraokeResultView: View {
    let result: NotchKaraokeResult
    /// The best take there has been, to hold this one against.
    var best: NotchKaraokeBest?
    let again: () -> Void
    var close: (() -> Void)?
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let text = FeatureStrings.notchKaraoke(l10n.language)
        let remarks = NotchKaraokeFeedback.bullets(for: result.report, strings: text)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                if let score = result.report.score {
                    Text(result.points.formatted())
                        .font(.system(size: 24, weight: .bold))
                        .monospacedDigit()
                        .accessibilityLabel("\(text.points) \(result.points)")
                    VStack(alignment: .leading, spacing: 2) {
                        NotchKaraokeStars(lit: NotchKaraokeTally.stars(for: score))
                        if result.newBest {
                            Text(text.newBest)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(NotchKaraokeCount.colour(.perfect))
                        }
                    }
                }
                Spacer(minLength: 0)
                NotchPillButton(title: text.again, prominent: true, action: again)
                if let close { NotchIconButton(symbol: "xmark", title: l10n.s.menuClose, action: close) }
            }
            if let score = result.report.score {
                HStack(alignment: .center, spacing: 16) {
                    VStack(spacing: 0) {
                        Text("\(score)")
                            .font(.system(size: 22, weight: .light))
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
                    Spacer(minLength: 0)
                }
            }
            if result.tally.judged > 0 {
                // How the stretches of it landed, and the longest run of them.
                HStack(spacing: 10) {
                    ForEach(NotchKaraokeSupport.counts(of: result.tally, strings: text), id: \.title) { count in
                        Text("\(count.title) \(count.value)").foregroundStyle(.secondary)
                    }
                    Text("\(result.tally.longest) \(text.combo)").foregroundStyle(.secondary)
                }
                .font(.caption)
                .monospacedDigit()
                .lineLimit(1)
            }
            HStack(spacing: 10) {
                if !result.title.isEmpty { Text(result.title).truncationMode(.tail) }
                Spacer(minLength: 0)
                // What there is to beat, unless this take just became it.
                if let best, !result.newBest {
                    Text("\(text.best) \(best.points.formatted())").monospacedDigit().layoutPriority(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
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
