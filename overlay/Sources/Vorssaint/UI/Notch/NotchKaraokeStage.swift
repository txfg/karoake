// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// A finished take's points as they come out of the island: how many, the
/// score that decided what they were worth, and what goes off around them.
struct NotchKaraokeBurst: Equatable {
    let points: Int
    let score: Int
    let newBest: Bool
    let show: NotchKaraokeShow
}

/// What the stage holds at the moment, for its view.
final class NotchKaraokeStageModel: ObservableObject {
    /// The words of a take that is being sung, and its count.
    @Published fileprivate(set) var words = false
    /// A finished take's points, and when they came out.
    @Published fileprivate(set) var burst: NotchKaraokeBurst?
    @Published fileprivate(set) var began = Date.distantPast
    /// A take that was asked for has no score, and says why.
    @Published fileprivate(set) var remark = false
    /// The closed island's size, which everything here keeps clear of.
    @Published fileprivate(set) var island = CGSize.zero
    /// What was shown for a while is on its way out.
    @Published fileprivate(set) var fading = false
}

/// What karaoke shows around the closed island, in a window of its own: the
/// line being sung and the one after it with the take's count, hung under
/// the island, and a finished take's points, which come out of one side of it
/// with something going off around them. Clicks pass straight through it, it
/// takes no focus, and it steps aside whenever the island opens, hides or
/// shows something of its own.
final class NotchKaraokeStage {
    static let shared = NotchKaraokeStage()
    /// Room for two lines of words under the island and for what goes off
    /// beside it. The window is clear around them.
    private static let size = CGSize(width: 1160, height: 400)
    /// The island's edge and the words keep this much apart.
    static let gap: CGFloat = 6

    private let model = NotchKaraokeStageModel()
    private var panel: OverlayPanel?
    private var islandWatch: AnyCancellable?
    private var placing = false
    private var settle: DispatchWorkItem?
    private var leave: DispatchWorkItem?
    /// How long a score stays once it is seen, and when it goes regardless.
    private var stay: TimeInterval?
    private var deadline = 0.0

    private init() {}

    /// The window as captures know it, which treat it as part of the island.
    var windowID: CGWindowID? {
        guard let panel, panel.isVisible, panel.windowNumber > 0 else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    /// The words and the count of a take that is being sung, until told
    /// otherwise.
    func setWords(_ shown: Bool) {
        guard model.words != shown else { return }
        model.words = shown
        guard shown else {
            if stay == nil { hide() }
            return
        }
        // The last take's points make way for this one's words.
        if stay != nil {
            leave?.cancel()
            leave = nil
            stay = nil
            clear()
        }
        watch()
    }

    /// A finished take's points, for a while. The while starts over when the
    /// island has had something of its own to say first, the next song's
    /// name as a rule, though never by much.
    func celebrate(_ burst: NotchKaraokeBurst, for seconds: TimeInterval) {
        clear()
        model.burst = burst
        model.began = Date()
        hold(for: seconds)
    }

    /// Why the take just finished has no score, for a while.
    func remark(for seconds: TimeInterval) {
        clear()
        model.remark = true
        hold(for: seconds)
    }

    func hide() {
        leave?.cancel()
        leave = nil
        stay = nil
        settle?.cancel()
        settle = nil
        islandWatch = nil
        clear()
        if model.words { model.words = false }
        if panel?.isVisible == true { panel?.orderOut(nil) }
        // The window goes with what it showed. A take a week away makes another.
        panel = nil
    }

    private func hold(for seconds: TimeInterval) {
        stay = seconds
        deadline = ProcessInfo.processInfo.systemUptime + seconds + NotchKaraokeSupport.scoreGrace
        watch()
        // Unseen, it waits a little longer for the island to let it out.
        leave(after: panel?.isVisible == true ? seconds : seconds + NotchKaraokeSupport.scoreGrace)
    }

    private func leave(after seconds: TimeInterval) {
        leave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settleScore() }
        leave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, seconds), execute: work)
    }

    /// The score has had its while. The window stays for a take's words.
    private func settleScore() {
        leave?.cancel()
        leave = nil
        // Where it can be seen it fades first, and is gone a moment later.
        if !model.fading, model.burst != nil || model.remark, panel?.isVisible == true {
            model.fading = true
            leave(after: Self.fade)
            return
        }
        stay = nil
        clear()
        if !model.words { hide() }
    }

    private static let fade = 0.25

    private func clear() {
        if model.burst != nil { model.burst = nil }
        if model.remark { model.remark = false }
        if model.fading { model.fading = false }
    }

    private func watch() {
        guard islandWatch == nil else { place(); return }
        // The island says when it moves, opens or hides, before it has. The
        // stage follows on the next turn of the main queue, and once more
        // when its animation has come to rest.
        islandWatch = NotchService.shared.objectWillChange.sink { [weak self] in self?.placeSoon() }
        place()
    }

    private func placeSoon() {
        if !placing {
            placing = true
            DispatchQueue.main.async { [weak self] in
                self?.placing = false
                self?.place()
            }
        }
        // One look after the last change, however many came in a row.
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.place() }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    private func place() {
        guard islandWatch != nil else { return }
        guard let island = NotchService.shared.closedIslandFrame() else {
            if panel?.isVisible == true { panel?.orderOut(nil) }
            return
        }
        // A score with next to none of its stay left does not come back for it.
        if let stay = self.stay, panel?.isVisible != true, deadline - ProcessInfo.processInfo.systemUptime < min(1, stay) {
            settleScore()
            guard islandWatch != nil else { return }
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        // No wider than the display the island is on, and hung from the
        // island's own top edge, with the island in the middle of it.
        let screen = NSScreen.screens.first { $0.frame.intersects(island) }?.frame
        let width = min(Self.size.width, screen?.width ?? Self.size.width)
        let frame = CGRect(x: (island.midX - width / 2).rounded(), y: (island.maxY - Self.size.height).rounded(),
                           width: width, height: Self.size.height)
        if model.island != island.size { model.island = island.size }
        let sharing: NSWindow.SharingType = NotchSupport.showsInCaptures() ? .readOnly : .none
        if panel.sharingType != sharing { panel.sharingType = sharing }
        let moved = panel.frame != frame
        if moved { panel.setFrame(frame, display: false) }
        // Under the island, so whatever the island grows covers the stage.
        // Windows are only ordered within a level, so it keeps the island's.
        let level = NotchService.shared.presentationWindow?.level ?? NotchPanel.normalLevel
        let levelled = panel.level != level
        if levelled { panel.level = level }
        let returning = !panel.isVisible
        if moved || returning || levelled { NotchService.shared.orderBelowIsland(panel) }
        guard returning, let stay else { return }
        // Points nobody saw come out do so again, now that they can be seen.
        if model.fading { model.fading = false }
        if model.burst != nil { model.began = Date() }
        leave(after: min(stay, deadline - ProcessInfo.processInfo.systemUptime))
    }

    private func makePanel() -> OverlayPanel {
        let panel = OverlayPanel(contentRect: CGRect(origin: .zero, size: Self.size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = NotchPanel.normalLevel
        panel.collectionBehavior = NotchPanel.overlayCollectionBehavior
        let host = NSHostingView(rootView: NotchKaraokeStageView(model: model))
        host.sizingOptions = []
        // The window lies over the camera housing, which is no reason to
        // move anything in it.
        host.safeAreaRegions = []
        panel.contentView = host
        return panel
    }
}

/// What the stage shows: the song's words and the take's count while it is
/// sung, and its points once it is over.
private struct NotchKaraokeStageView: View {
    @ObservedObject var model: NotchKaraokeStageModel
    @ObservedObject private var karaoke = NotchKaraokeService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let text = FeatureStrings.notchKaraoke(l10n.language)
        ZStack(alignment: .top) {
            VStack(spacing: 4) {
                if model.words {
                    NotchKaraokeVerses()
                    NotchKaraokeCount(meter: karaoke.meter, text: text, plated: true)
                } else if model.remark, let result = karaoke.result {
                    // Without a score the one remark is why there is none.
                    NotchKaraokeCaption(first: NotchKaraokeFeedback.bullets(for: result.report, strings: text, limit: 1).first
                        ?? text.feedbackTooShort)
                }
            }
            .padding(.top, model.island.height + NotchKaraokeStage.gap)
            if let burst = model.burst {
                NotchKaraokeBurstView(burst: burst, began: model.began, text: text, island: model.island)
                    .id(model.began)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(model.fading ? 0 : 1)
        .animation(reduceMotion || !model.fading ? nil : .easeOut(duration: 0.25), value: model.fading)
        // The page says the same to VoiceOver, once, when it is asked.
        .accessibilityHidden(true)
    }
}

/// A finished take's points, coming out of the island on one side with a
/// show of neon as large as the take was good: fireworks, stars, lamps,
/// streaks, a lit floor or confetti. Everything is placed from the time
/// since it began, so each frame is drawn from the same plan.
private struct NotchKaraokeBurstView: View {
    let burst: NotchKaraokeBurst
    let began: Date
    let text: NotchKaraokeStrings
    let island: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Something is still moving. The clock stops once nothing is.
    @State private var live = true

    /// The card is out before anything goes off around it.
    private static let arrival = 0.45
    private static let fuse = 0.3

    var body: some View {
        let moving = live && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moving)) { timeline in
            // At rest it is as it ends: all of its points, and nothing in the air.
            let age = moving ? max(0, timeline.date.timeIntervalSince(began)) : Double.infinity
            GeometryReader { proxy in
                let out = Self.out(at: age)
                let rest = self.rest(in: proxy.size)
                let from = self.origin(in: proxy.size)
                Canvas { context, size in
                    Self.draw(burst.show, at: age - Self.fuse, around: rest, island: island, in: &context, size: size)
                }
                card(at: age)
                    .scaleEffect(0.3 + 0.7 * out)
                    .opacity(min(1, age / 0.12))
                    .position(x: from.x + (rest.x - from.x) * out, y: from.y + (rest.y - from.y) * out)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            let lasting = Self.fuse + max(burst.show.duration, 1.6) + 0.2
            DispatchQueue.main.asyncAfter(deadline: .now() + lasting) { live = false }
        }
    }

    /// How far out of the island the card is, a little past its place before
    /// it settles there.
    private static func out(at age: Double) -> CGFloat {
        guard age < arrival else { return 1 }
        let back = age / arrival - 1
        return CGFloat(1 + 2.70158 * back * back * back + 1.70158 * back * back)
    }

    /// Where the points come to rest: beside the island, clear of the menu
    /// bar it sits in, or under it.
    private func rest(in size: CGSize) -> CGPoint {
        let beside = island.width / 2 + 104
        // Half the card's height under the bar's lower edge.
        let under = max(island.height, 28) + NotchKaraokeStage.gap + (burst.newBest ? 40 : 32)
        switch burst.show.side {
        case .left: return CGPoint(x: max(84, size.width / 2 - beside), y: under)
        case .right: return CGPoint(x: min(size.width - 84, size.width / 2 + beside), y: under)
        case .below: return CGPoint(x: size.width / 2, y: island.height + NotchKaraokeStage.gap + (burst.newBest ? 40 : 32))
        }
    }

    /// Where they come out from: behind the island's edge on that side.
    private func origin(in size: CGSize) -> CGPoint {
        let inside = max(0, island.width / 2 - 24)
        switch burst.show.side {
        case .left: return CGPoint(x: size.width / 2 - inside, y: island.height / 2)
        case .right: return CGPoint(x: size.width / 2 + inside, y: island.height / 2)
        case .below: return CGPoint(x: size.width / 2, y: island.height / 2)
        }
    }

    private func card(at age: Double) -> some View {
        let stars = burst.show.stars
        // The points count up as they come out, and the stars light one by one.
        let counted = min(1, age / 0.9)
        let shown = counted >= 1 ? burst.points
            : Int((Double(burst.points) * (1 - pow(1 - counted, 3)) / 10).rounded()) * 10
        let lit = age.isFinite ? min(stars, max(0, Int((age - 0.5) / 0.14))) : stars
        // The card is edged in the colours of what goes off around it.
        let edge = stars == 1 ? [Color.white.opacity(0.5)] : burst.show.palette.map { Self.neon($0) }
        return VStack(spacing: 3) {
            if burst.newBest {
                HStack(spacing: 4) {
                    Image(systemName: "crown.fill")
                    Text(text.newBest)
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.yellow)
            }
            Text(shown.formatted())
                .font(.system(size: 24, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(.white)
            HStack(spacing: 6) {
                NotchKaraokeStars(lit: lit)
                Text("\(text.score) \(burst.score)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(LinearGradient(colors: edge, startPoint: .leading, endPoint: .trailing), lineWidth: 1.5)
        }
        // And glows in the first of them, more for a take worth more.
        .shadow(color: edge[0].opacity(stars >= 3 ? 0.6 : 0.3), radius: stars >= 3 ? 10 : 5)
        .fixedSize()
    }

    private static func colour(_ hue: Double?) -> Color {
        hue.map { Color(hue: $0, saturation: 0.72, brightness: 1) } ?? Color.white
    }

    /// A colour as a lit tube has it.
    private static func neon(_ hue: Double) -> Color {
        Color(hue: hue, saturation: 0.85, brightness: 1)
    }

    /// Everything that is in the air at `time`, around where the points stand.
    private static func draw(_ show: NotchKaraokeShow, at time: Double, around centre: CGPoint, island: CGSize,
                             in context: inout GraphicsContext, size: CGSize) {
        guard time >= 0, time < show.duration else { return }
        // The desktop behind is dimmed a little, as a room is for a stage,
        // so that light shows on a bright window too.
        let dim = min(1, time / 0.25) * min(1, (show.duration - time) / 0.5) * (show.stars >= 3 ? 0.42 : 0.28)
        context.fill(Path(ellipseIn: disc(at: centre, radius: 310)),
                     with: .radialGradient(Gradient(colors: [Color.black.opacity(dim), Color.black.opacity(0)]),
                                           center: centre, startRadius: 40, endRadius: 310))
        // Light on light, as beams and sparks crossing each other are.
        context.blendMode = .plusLighter
        if let floor = show.floor { draw(floor, of: show, at: time, around: centre, in: &context) }
        for beam in show.beams {
            guard let aim = show.aim(of: beam, at: time) else { continue }
            // The lamps hang in a row beside the island, at the screen's edge.
            let out = island.width / 2 + 22 + CGFloat(abs(beam.slot) - 1) * 42
            let lamp = CGPoint(x: size.width / 2 + (beam.slot < 0 ? -out : out), y: 3)
            let length = CGFloat(beam.length)
            let along = CGPoint(x: CGFloat(sin(aim.angle)), y: CGFloat(cos(aim.angle)))
            let far = CGPoint(x: lamp.x + along.x * length, y: lamp.y + along.y * length)
            let half = length * 0.14
            var cone = Path()
            cone.move(to: lamp)
            cone.addLine(to: CGPoint(x: far.x + along.y * half, y: far.y - along.x * half))
            cone.addLine(to: CGPoint(x: far.x - along.y * half, y: far.y + along.x * half))
            cone.closeSubpath()
            let colour = neon(beam.hue)
            context.fill(cone, with: .linearGradient(Gradient(colors: [colour.opacity(aim.glow * 0.7), colour.opacity(0)]),
                                                     startPoint: lamp, endPoint: far))
            context.fill(Path(ellipseIn: disc(at: lamp, radius: 3.5)), with: .color(Color.white.opacity(aim.glow)))
        }
        for streak in show.streaks {
            guard let place = show.place(of: streak, at: time) else { continue }
            let along = CGPoint(x: CGFloat(cos(streak.angle)), y: CGFloat(sin(streak.angle)))
            let tip = CGPoint(x: centre.x + along.x * CGFloat(place.far), y: centre.y + along.y * CGFloat(place.far))
            var line = Path()
            line.move(to: CGPoint(x: centre.x + along.x * CGFloat(place.near), y: centre.y + along.y * CGFloat(place.near)))
            line.addLine(to: tip)
            if streak.head {
                // An arrowhead: two arms swept back from the front.
                let back = CGPoint(x: tip.x - along.x * 9, y: tip.y - along.y * 9)
                let out = CGPoint(x: along.y * 6.5, y: -along.x * 6.5)
                line.move(to: CGPoint(x: back.x + out.x, y: back.y + out.y))
                line.addLine(to: tip)
                line.addLine(to: CGPoint(x: back.x - out.x, y: back.y - out.y))
            }
            tube(line, neon(streak.hue), glow: place.glow, width: 1.8, in: &context)
        }
        for outline in show.outlines {
            guard let place = show.place(of: outline, at: time) else { continue }
            let middle = CGPoint(x: centre.x + CGFloat(place.x), y: centre.y + CGFloat(place.y))
            tube(star(points: outline.points, at: middle, radius: CGFloat(place.size), turn: CGFloat(place.turn)),
                 neon(outline.hue), glow: place.glow, width: outline.swell > 0 ? 2.2 : 1.5, in: &context)
        }
        for piece in show.confetti {
            guard let place = show.place(of: piece, at: time) else { continue }
            // A slip of paper seen flat, on edge, and flat again as it falls.
            let middle = CGPoint(x: centre.x + CGFloat(place.x), y: centre.y + CGFloat(place.y))
            let wide = CGFloat(piece.width) / 2
            let tall = CGFloat(piece.height) / 2 * max(0.15, CGFloat(abs(place.face)))
            let turn = CGFloat(place.turn)
            let across = CGPoint(x: cos(turn) * wide, y: sin(turn) * wide)
            let down = CGPoint(x: -sin(turn) * tall, y: cos(turn) * tall)
            var slip = Path()
            slip.move(to: CGPoint(x: middle.x - across.x - down.x, y: middle.y - across.y - down.y))
            slip.addLine(to: CGPoint(x: middle.x + across.x - down.x, y: middle.y + across.y - down.y))
            slip.addLine(to: CGPoint(x: middle.x + across.x + down.x, y: middle.y + across.y + down.y))
            slip.addLine(to: CGPoint(x: middle.x - across.x + down.x, y: middle.y - across.y + down.y))
            slip.closeSubpath()
            context.fill(slip, with: .color(neon(piece.hue).opacity(place.glow * (place.face < 0 ? 0.6 : 0.95))))
        }
        if let firework = show.firework { draw(firework, at: time, around: centre, in: &context) }
    }

    private static func draw(_ floor: NotchKaraokeShow.Floor, of show: NotchKaraokeShow, at time: Double,
                             around centre: CGPoint, in context: inout GraphicsContext) {
        for row in 0..<floor.rows {
            for column in 0..<floor.columns {
                guard let light = show.light(of: floor, column: column, row: row, at: time), light.glow > 0.03 else { continue }
                let middle = CGPoint(x: centre.x + CGFloat(light.x), y: centre.y + CGFloat(light.y))
                let half = CGFloat(light.size) / 2
                let lamp = CGRect(x: middle.x - half, y: middle.y - half, width: half * 2, height: half * 2)
                context.fill(Path(roundedRect: lamp, cornerRadius: half * 0.4), with: .color(neon(light.hue).opacity(light.glow)))
                // The brightest of them glow past their edges.
                guard light.glow > 0.5 else { continue }
                context.fill(Path(ellipseIn: disc(at: middle, radius: half * 2.6)),
                             with: .color(neon(light.hue).opacity((light.glow - 0.5) * 0.4)))
            }
        }
    }

    /// A line of light as a tube shows it: a wide faint glow, the tube in
    /// its colour, and the white heart of it.
    private static func tube(_ path: Path, _ colour: Color, glow: Double, width: CGFloat, in context: inout GraphicsContext) {
        context.stroke(path, with: .color(colour.opacity(glow * 0.16)),
                       style: StrokeStyle(lineWidth: width * 5, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(colour.opacity(glow * 0.6)),
                       style: StrokeStyle(lineWidth: width * 2.2, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(Color.white.opacity(glow * 0.9)),
                       style: StrokeStyle(lineWidth: width * 0.8, lineCap: .round, lineJoin: .round))
    }

    private static func star(points: Int, at centre: CGPoint, radius: CGFloat, turn: CGFloat) -> Path {
        var path = Path()
        let inner = radius * (points == 4 ? 0.34 : 0.46)
        for corner in 0..<(points * 2) {
            let angle = turn - .pi / 2 + CGFloat(corner) * .pi / CGFloat(points)
            let reach = corner % 2 == 0 ? radius : inner
            let point = CGPoint(x: centre.x + cos(angle) * reach, y: centre.y + sin(angle) * reach)
            if corner == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private static func draw(_ firework: NotchKaraokeFirework, at time: Double, around centre: CGPoint,
                             in context: inout GraphicsContext) {
        guard time >= 0, time < firework.duration else { return }
        // A colour for each burst, which all of its sparks share.
        let colours = firework.bursts.map { colour($0.hue) }
        for (index, burst) in firework.bursts.enumerated() {
            let middle = CGPoint(x: centre.x + CGFloat(burst.x), y: centre.y + CGFloat(burst.y))
            if let flash = firework.flash(of: burst, at: time) {
                context.fill(Path(ellipseIn: disc(at: middle, radius: CGFloat(flash.radius))),
                             with: .color(colours[index].opacity(flash.glow)))
            }
            guard let ring = firework.ring(of: burst, at: time) else { continue }
            context.stroke(Path(ellipseIn: disc(at: middle, radius: CGFloat(ring.radius))),
                           with: .color(colours[index].opacity(ring.glow)), style: StrokeStyle(lineWidth: 1.5))
        }
        for spark in firework.sparks {
            guard let place = firework.place(of: spark, at: time) else { continue }
            let colour = colours[spark.burst]
            let point = CGPoint(x: centre.x + CGFloat(place.x), y: centre.y + CGFloat(place.y))
            // A short tail behind whatever is still flying and still bright.
            if !spark.glitter, place.glow > 0.1, let before = firework.place(of: spark, at: time - 0.07) {
                var tail = Path()
                tail.move(to: CGPoint(x: centre.x + CGFloat(before.x), y: centre.y + CGFloat(before.y)))
                tail.addLine(to: point)
                context.stroke(tail, with: .color(colour.opacity(place.glow * 0.45)),
                               style: StrokeStyle(lineWidth: CGFloat(spark.size) * 0.7, lineCap: .round))
            }
            context.fill(Path(ellipseIn: disc(at: point, radius: CGFloat(spark.size) / 2)),
                         with: .color(colour.opacity(place.glow)))
        }
    }

    private static func disc(at centre: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
    }
}

/// Five stars, as many lit as a take earned.
struct NotchKaraokeStars: View {
    let lit: Int
    var size: CGFloat = 9

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { star in
                Image(systemName: star < lit ? "star.fill" : "star")
                    .foregroundStyle(star < lit ? Color.yellow : Color.white.opacity(0.25))
            }
        }
        .font(.system(size: size, weight: .semibold))
        // Whatever shows them says the same in words.
        .accessibilityHidden(true)
    }
}

/// The sung line over the next one, changing only where the lyrics do. Shows
/// nothing for a song without timed words, or with a video's borrowed ones
/// before they are lined up.
struct NotchKaraokeVerses: View {
    @ObservedObject private var music = NotchMusicService.shared
    @ObservedObject private var lyrics = NotchLyricsService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        if let playback = music.playback, playback.hasPosition, let words = lyrics.lyrics,
           !words.instrumental, !words.lines.isEmpty, lyrics.fitted {
            TimelineView(.explicit(words.changeDates(for: playback, offset: lyrics.offset, from: .now))) { context in
                let verses = NotchKaraokeSupport.verses(of: words, at: playback.position(at: context.date),
                                                        offset: lyrics.offset)
                NotchKaraokeCaption(first: verses.now ?? FeatureStrings.notchMusicExtras(l10n.language).waiting,
                                    second: verses.next, waiting: verses.now == nil)
            }
        }
    }
}

/// Two lines on the island's own black: the one that matters, and a quieter
/// one under it.
struct NotchKaraokeCaption: View {
    let first: String
    var second: String?
    /// The first line is a note about the song and not a line of it.
    var waiting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 2) {
            Text(first)
                .font(.system(size: 15, weight: waiting ? .medium : .bold))
                .foregroundStyle(.white.opacity(waiting ? 0.55 : 1))
            if let second {
                Text(second)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .lineLimit(1)
        // A long line is set a little smaller before it is cut short.
        .minimumScaleFactor(0.7)
        .truncationMode(.tail)
        .multilineTextAlignment(.center)
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: first)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
