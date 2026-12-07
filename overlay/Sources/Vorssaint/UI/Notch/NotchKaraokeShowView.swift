// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A finished take's points as they come out of the island: how many, the
/// score that decided what they were worth, and what goes off around them.
struct NotchKaraokeBurst: Equatable {
    let points: Int
    let score: Int
    let newBest: Bool
    let show: NotchKaraokeShow
}

/// One moment of a finished take's points coming out of the island on one
/// side, with its show of neon about them. Everything is placed from the
/// time since it began, so each frame is drawn from the same plan, and
/// nothing here knows more of the app than the plan and two words.
struct NotchKaraokeBurstFrame: View {
    let burst: NotchKaraokeBurst
    /// What a score is called, and a take better than any before it.
    let score: String
    let best: String
    /// The closed island's size, which the points come out from under.
    let island: CGSize
    /// Seconds since they began to come out. At rest it is infinite: all
    /// of the points, and nothing in the air.
    let age: Double

    /// The island's edge and what hangs under it keep this much apart.
    static let gap: CGFloat = 6
    /// The card is out before anything goes off around it.
    static let arrival = 0.45
    static let fuse = 0.3

    var body: some View {
        GeometryReader { proxy in
            let out = Self.out(at: age)
            let rest = self.rest(in: proxy.size)
            let from = self.origin(in: proxy.size)
            Canvas { context, size in
                NotchKaraokeShowArt.draw(burst.show, at: age - Self.fuse, around: rest, island: island, in: &context, size: size)
            }
            card
                .scaleEffect(0.3 + 0.7 * out)
                .opacity(min(1, age / 0.12))
                .position(x: from.x + (rest.x - from.x) * out, y: from.y + (rest.y - from.y) * out)
        }
    }

    /// How long there is something moving in it.
    static func lasting(_ show: NotchKaraokeShow) -> Double {
        fuse + max(show.duration, 1.6) + 0.2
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
        let under = max(island.height, 28) + Self.gap + (burst.newBest ? 40 : 32)
        switch burst.show.side {
        case .left: return CGPoint(x: max(84, size.width / 2 - beside), y: under)
        case .right: return CGPoint(x: min(size.width - 84, size.width / 2 + beside), y: under)
        case .below: return CGPoint(x: size.width / 2, y: island.height + Self.gap + (burst.newBest ? 40 : 32))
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

    private var card: some View {
        let stars = burst.show.stars
        // The points count up as they come out, and the stars light one by one.
        let counted = min(1, age / 0.9)
        let shown = counted >= 1 ? burst.points
            : Int((Double(burst.points) * (1 - pow(1 - counted, 3)) / 10).rounded()) * 10
        let lit = age.isFinite ? min(stars, max(0, Int((age - 0.5) / 0.14))) : stars
        // The card is edged in the two colours of what goes off around it.
        let edge = stars == 1 ? [Color.white.opacity(0.5)] : burst.show.palette.prefix(2).map { NotchKaraokeShowArt.neon($0) }
        return VStack(spacing: 3) {
            if burst.newBest {
                HStack(spacing: 4) {
                    Image(systemName: "crown.fill")
                    Text(best)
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
                Text("\(score) \(burst.score)")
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

/// How a show's plan is drawn. Light is drawn as light is seen: everything
/// lit is drawn three times, once wide and once close and both out of
/// focus, for the glow it throws, and once sharp with a white heart, for
/// the thing itself, and all of it adds up where it crosses. Paper is
/// paper, and is drawn once.
enum NotchKaraokeShowArt {
    /// From the outside in.
    fileprivate enum Pass { case halo, glow, core }

    /// A colour as a lit tube has it.
    static func neon(_ hue: Double?) -> Color {
        hue.map { Color(hue: $0, saturation: 0.9, brightness: 1) } ?? Color.white
    }

    /// The same where it burns hottest.
    private static func pale(_ hue: Double?) -> Color {
        hue.map { Color(hue: $0, saturation: 0.3, brightness: 1) } ?? Color.white
    }

    /// Everything that is in the air at `time`, about the island and about
    /// where the points stand.
    static func draw(_ show: NotchKaraokeShow, at time: Double, around centre: CGPoint, island: CGSize,
                     in context: inout GraphicsContext, size: CGSize) {
        guard time >= 0, time < show.duration else { return }
        let scene = Scene(show: show, time: time, centre: centre, island: island, size: size)
        scene.shade(in: &context)
        var wide = context
        wide.blendMode = .plusLighter
        wide.addFilter(.blur(radius: 16))
        wide.drawLayer { layer in scene.light(.halo, in: &layer) }
        var close = context
        close.blendMode = .plusLighter
        close.addFilter(.blur(radius: 4.5))
        close.drawLayer { layer in scene.light(.glow, in: &layer) }
        var sharp = context
        scene.light(.core, in: &sharp)
        scene.paper(in: &context)
    }

    fileprivate struct Scene {
        let show: NotchKaraokeShow
        let time: Double
        /// Where the points stand.
        let centre: CGPoint
        let island: CGSize
        let size: CGSize

        /// The middle of the island's top edge.
        private var top: CGPoint { CGPoint(x: size.width / 2, y: 0) }

        /// The desktop behind is dimmed a little, as a room is for a stage,
        /// so that light shows on a bright window too. Darkest under the
        /// island, and not at all by the window's edges.
        func shade(in context: inout GraphicsContext) {
            let dim = min(1, time / 0.25) * min(1, (show.duration - time) / 0.5) * (show.stars >= 3 ? 0.5 : 0.32)
            let reach = size.height - 8
            var room = context
            room.translateBy(x: top.x, y: 0)
            room.scaleBy(x: size.width / 2 / reach, y: 1)
            room.fill(Path(ellipseIn: disc(at: .zero, radius: reach)),
                      with: .radialGradient(Gradient(stops: [.init(color: Color.black.opacity(dim), location: 0),
                                                             .init(color: Color.black.opacity(dim * 0.7), location: 0.45),
                                                             .init(color: Color.black.opacity(0), location: 1)]),
                                            center: .zero, startRadius: 0, endRadius: reach))
        }

        func light(_ pass: Pass, in context: inout GraphicsContext) {
            // Light on light, as beams and tubes crossing each other are.
            context.blendMode = .plusLighter
            if let floor = show.floor { draw(floor, pass, in: &context) }
            beams(pass, in: &context)
            sign(pass, in: &context)
            rays(pass, in: &context)
            comets(pass, in: &context)
            outlines(pass, in: &context)
            glints(pass, in: &context)
            if let firework = show.firework { draw(firework, pass, in: &context) }
        }

        /// The tube under the island's lower edge.
        private func sign(_ pass: Pass, in context: inout GraphicsContext) {
            guard island.width > 60 else { return }
            let half = island.width / 2 - 14
            var path = Path()
            path.move(to: CGPoint(x: top.x - half, y: island.height + 2.5))
            path.addLine(to: CGPoint(x: top.x + half, y: island.height + 2.5))
            tube(path, hue: show.palette[0], glow: show.sign(at: time), width: 2.2, pass, in: &context)
        }

        private func draw(_ floor: NotchKaraokeShow.Floor, _ pass: Pass, in context: inout GraphicsContext) {
            guard pass != .glow else { return }
            for row in 0..<floor.rows {
                for column in 0..<floor.columns {
                    guard let light = show.light(of: floor, column: column, row: row, at: time), light.glow > 0.03 else { continue }
                    let tile = show.tile(of: floor, column: column, row: row)
                    // A dark line's width between each tile and the next.
                    let seam = 1.2 + CGFloat(row) * 0.3
                    var quad = Path()
                    quad.move(to: CGPoint(x: top.x + CGFloat(tile.far.left) + seam, y: CGFloat(tile.far.y) + seam))
                    quad.addLine(to: CGPoint(x: top.x + CGFloat(tile.far.right) - seam, y: CGFloat(tile.far.y) + seam))
                    quad.addLine(to: CGPoint(x: top.x + CGFloat(tile.near.right) - seam, y: CGFloat(tile.near.y) - seam))
                    quad.addLine(to: CGPoint(x: top.x + CGFloat(tile.near.left) + seam, y: CGFloat(tile.near.y) - seam))
                    quad.closeSubpath()
                    let hue = show.palette[light.tone]
                    if pass == .halo {
                        context.fill(quad, with: .color(NotchKaraokeShowArt.neon(hue).opacity(light.glow * 0.55)))
                        continue
                    }
                    context.fill(quad, with: .color(NotchKaraokeShowArt.neon(hue).opacity(light.glow * 0.8)))
                    // The brightest of them burn white in the middle.
                    guard light.glow > 0.6 else { continue }
                    context.fill(quad, with: .color(NotchKaraokeShowArt.pale(hue).opacity((light.glow - 0.6) * 1.2)))
                }
            }
        }

        private func beams(_ pass: Pass, in context: inout GraphicsContext) {
            for beam in show.beams {
                guard let aim = show.aim(of: beam, at: time) else { continue }
                // The lamps hang in a row beside the island, at the screen's edge.
                let out = island.width / 2 + 26 + CGFloat(abs(beam.slot) - 1) * 46
                let lamp = CGPoint(x: top.x + (beam.slot < 0 ? -out : out), y: 3)
                let colour = NotchKaraokeShowArt.neon(beam.hue)
                if pass == .core {
                    // The lamp itself: a point of white, and its flare.
                    let flare = CGRect(x: lamp.x - 20, y: lamp.y - 1.6, width: 40, height: 3.2)
                    context.fill(Path(ellipseIn: flare), with: .color(colour.opacity(aim.glow * 0.9)))
                    context.fill(Path(ellipseIn: disc(at: lamp, radius: 3)), with: .color(Color.white.opacity(aim.glow)))
                    continue
                }
                let length = CGFloat(beam.length)
                let along = CGPoint(x: CGFloat(sin(aim.angle)), y: CGFloat(cos(aim.angle)))
                let far = CGPoint(x: lamp.x + along.x * length, y: lamp.y + along.y * length)
                func cone(_ spread: CGFloat, _ colour: Color, _ strength: Double) {
                    let half = length * spread
                    var cone = Path()
                    cone.move(to: lamp)
                    cone.addLine(to: CGPoint(x: far.x + along.y * half, y: far.y - along.x * half))
                    cone.addLine(to: CGPoint(x: far.x - along.y * half, y: far.y + along.x * half))
                    cone.closeSubpath()
                    // Brightest at the lamp, and lost in the air well before its end.
                    let fall = Gradient(stops: [.init(color: colour.opacity(strength), location: 0),
                                                .init(color: colour.opacity(strength * 0.4), location: 0.45),
                                                .init(color: colour.opacity(0), location: 1)])
                    context.fill(cone, with: .linearGradient(fall, startPoint: lamp, endPoint: far))
                }
                cone(pass == .halo ? 0.16 : 0.11, colour, aim.glow * (pass == .halo ? 0.5 : 0.8))
                // And hottest down its middle.
                if pass == .glow { cone(0.035, NotchKaraokeShowArt.pale(beam.hue), aim.glow * 0.45) }
            }
        }

        private func rays(_ pass: Pass, in context: inout GraphicsContext) {
            for ray in show.rays {
                guard let place = show.place(of: ray, at: time) else { continue }
                let along = CGPoint(x: CGFloat(cos(ray.angle)), y: CGFloat(sin(ray.angle)))
                var line = Path()
                line.move(to: CGPoint(x: centre.x + along.x * CGFloat(place.near), y: centre.y + along.y * CGFloat(place.near)))
                line.addLine(to: CGPoint(x: centre.x + along.x * CGFloat(place.far), y: centre.y + along.y * CGFloat(place.far)))
                tube(line, hue: ray.hue, glow: place.glow, width: 3, pass, in: &context)
            }
            for bulb in show.bulbs {
                guard let glow = show.glow(of: bulb, at: time) else { continue }
                let middle = CGPoint(x: centre.x + CGFloat(cos(bulb.angle) * bulb.reach),
                                     y: centre.y + CGFloat(sin(bulb.angle) * bulb.reach))
                spot(at: middle, radius: 3.4, hue: bulb.hue, glow: glow, pass, in: &context)
            }
        }

        private func outlines(_ pass: Pass, in context: inout GraphicsContext) {
            for outline in show.outlines {
                guard let place = show.place(of: outline, at: time) else { continue }
                let middle = CGPoint(x: centre.x + CGFloat(outline.x), y: centre.y + CGFloat(outline.y))
                let radius = CGFloat(place.size)
                tube(star(at: middle, radius: radius, turn: CGFloat(place.turn)), hue: outline.hue, glow: place.glow,
                     width: radius >= 30 ? 3.2 : 2.4, pass, in: &context)
                guard let inner = outline.inner else { continue }
                tube(star(at: middle, radius: radius * 0.52, turn: CGFloat(place.turn)), hue: inner, glow: place.glow,
                     width: 2, pass, in: &context)
            }
        }

        private func glints(_ pass: Pass, in context: inout GraphicsContext) {
            for glint in show.glints {
                guard let place = show.place(of: glint, at: time) else { continue }
                let middle = CGPoint(x: centre.x + CGFloat(glint.x), y: centre.y + CGFloat(glint.y))
                self.glint(at: middle, radius: CGFloat(place.size), turn: CGFloat(place.turn), hue: glint.hue, glow: place.glow,
                           pass, in: &context)
            }
        }

        private func comets(_ pass: Pass, in context: inout GraphicsContext) {
            let links = 9
            for comet in show.comets {
                guard let head = show.place(of: comet, at: time) else { continue }
                var last = CGPoint(x: centre.x + CGFloat(head.x), y: centre.y + CGFloat(head.y))
                let front = last
                // Its tail is where it has just been, thinner the longer ago.
                for link in 1...links {
                    guard let before = show.place(of: comet, at: time - Double(link) * 0.016) else { break }
                    let next = CGPoint(x: centre.x + CGFloat(before.x), y: centre.y + CGFloat(before.y))
                    let left = 1 - CGFloat(link - 1) / CGFloat(links)
                    var piece = Path()
                    piece.move(to: last)
                    piece.addLine(to: next)
                    tube(piece, hue: comet.hue, glow: head.glow * Double(left), width: 0.8 + 3.2 * left, pass, in: &context)
                    last = next
                }
                glint(at: front, radius: 11, turn: 0.4, hue: comet.hue, glow: head.glow, pass, in: &context)
            }
        }

        private func draw(_ firework: NotchKaraokeFirework, _ pass: Pass, in context: inout GraphicsContext) {
            guard time < firework.duration else { return }
            // Each burst in one of the show's colours, which all of its
            // sparks share. A take with one star has its one burst in white.
            let hues: [Double?] = firework.bursts.indices.map { firework.bursts[$0].hue == nil ? nil : show.palette[$0 % show.palette.count] }
            for (index, burst) in firework.bursts.enumerated() {
                let middle = CGPoint(x: centre.x + CGFloat(burst.x), y: centre.y + CGFloat(burst.y))
                if pass == .halo, let flash = firework.flash(of: burst, at: time) {
                    context.fill(Path(ellipseIn: disc(at: middle, radius: CGFloat(flash.radius))),
                                 with: .color(NotchKaraokeShowArt.pale(hues[index]).opacity(flash.glow)))
                }
                guard pass != .halo, let ring = firework.ring(of: burst, at: time) else { continue }
                let colour = pass == .glow ? NotchKaraokeShowArt.neon(hues[index]) : NotchKaraokeShowArt.pale(hues[index])
                context.stroke(Path(ellipseIn: disc(at: middle, radius: CGFloat(ring.radius))),
                               with: .color(colour.opacity(ring.glow)), style: StrokeStyle(lineWidth: pass == .glow ? 3 : 1.2))
            }
            for spark in firework.sparks {
                guard let place = firework.place(of: spark, at: time), place.glow > 0.02 else { continue }
                let hue = hues[spark.burst]
                let point = CGPoint(x: centre.x + CGFloat(place.x), y: centre.y + CGFloat(place.y))
                let wide = CGFloat(spark.size) * 1.25
                if pass == .halo {
                    context.fill(Path(ellipseIn: disc(at: point, radius: wide * 1.7)),
                                 with: .color(NotchKaraokeShowArt.neon(hue).opacity(place.glow * 0.55)))
                    continue
                }
                // A tail behind whatever is still flying, as long as it is fast.
                if !spark.glitter, let before = firework.place(of: spark, at: time - 0.085) {
                    var tail = Path()
                    tail.move(to: CGPoint(x: centre.x + CGFloat(before.x), y: centre.y + CGFloat(before.y)))
                    tail.addLine(to: point)
                    let colour = pass == .glow ? NotchKaraokeShowArt.neon(hue) : NotchKaraokeShowArt.pale(hue)
                    context.stroke(tail, with: .linearGradient(Gradient(colors: [colour.opacity(0), colour.opacity(place.glow * 0.9)]),
                                                               startPoint: CGPoint(x: centre.x + CGFloat(before.x),
                                                                                   y: centre.y + CGFloat(before.y)),
                                                               endPoint: point),
                                   style: StrokeStyle(lineWidth: wide * (pass == .glow ? 0.9 : 0.4), lineCap: .round))
                }
                let colour = pass == .glow ? NotchKaraokeShowArt.neon(hue) : Color.white
                context.fill(Path(ellipseIn: disc(at: point, radius: wide * (pass == .glow ? 0.75 : 0.36))),
                             with: .color(colour.opacity(place.glow)))
            }
        }

        /// Paper is not light: it is its own colour wherever it is, and
        /// hides what is behind it.
        func paper(in context: inout GraphicsContext) {
            for piece in show.confetti {
                guard let place = show.place(of: piece, at: time) else { continue }
                // Out from under the end of the island it was shot from.
                let middle = CGPoint(x: top.x + CGFloat(piece.way) * max(0, island.width / 2 - 6) + CGFloat(place.x),
                                     y: max(8, island.height - 8) + CGFloat(place.y))
                // Its back is duller than its face, and what is far is fainter.
                let bright = place.face < 0 ? 0.72 : 1
                let colour = (piece.tone.map { Color(hue: show.palette[$0], saturation: 0.78, brightness: bright) }
                    ?? Color(white: bright)).opacity(place.glow * (piece.depth < 0.9 ? 0.8 : 1))
                let turn = CGFloat(place.turn)
                let across = CGPoint(x: cos(turn), y: sin(turn))
                let down = CGPoint(x: -sin(turn), y: cos(turn))
                let wide = CGFloat(piece.size)
                // Seen flat, on edge, and flat again as it falls.
                let seen = max(0.18, CGFloat(abs(place.face)))
                func point(_ along: CGFloat, _ off: CGFloat) -> CGPoint {
                    CGPoint(x: middle.x + across.x * along + down.x * off, y: middle.y + across.y * along + down.y * off)
                }
                switch piece.kind {
                case .slip:
                    let tall = wide * 0.8 * seen
                    var slip = Path()
                    slip.move(to: point(-wide / 2, -tall))
                    slip.addLine(to: point(wide / 2, -tall))
                    slip.addLine(to: point(wide / 2, tall))
                    slip.addLine(to: point(-wide / 2, tall))
                    slip.closeSubpath()
                    context.fill(slip, with: .color(colour))
                case .disc:
                    // A round of it, turned on its side as far as it has flipped.
                    let tall = wide * 0.55 * seen
                    let round = Path(ellipseIn: CGRect(x: -wide * 0.55, y: -tall, width: wide * 1.1, height: tall * 2))
                        .applying(CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: turn))
                    context.fill(round, with: .color(colour))
                case .ribbon:
                    // A curl of it, which uncurls and curls as it turns over.
                    var curl = Path()
                    let bend = wide * 0.9 * CGFloat(place.face)
                    curl.move(to: point(-wide * 1.3, 0))
                    curl.addCurve(to: point(wide * 1.3, 0), control1: point(-wide * 0.4, bend), control2: point(wide * 0.4, -bend))
                    context.stroke(curl, with: .color(colour), style: StrokeStyle(lineWidth: max(1.4, wide * 0.3), lineCap: .round))
                }
            }
        }

        /// A line of light as a tube shows it: the glow it throws, the
        /// tube in its colour, and the white heart of it.
        private func tube(_ path: Path, hue: Double?, glow: Double, width: CGFloat, _ pass: Pass, in context: inout GraphicsContext) {
            guard glow > 0.01 else { return }
            func stroke(_ colour: Color, _ wide: CGFloat) {
                context.stroke(path, with: .color(colour), style: StrokeStyle(lineWidth: wide, lineCap: .round, lineJoin: .round))
            }
            switch pass {
            case .halo:
                stroke(NotchKaraokeShowArt.neon(hue).opacity(glow * 0.6), width * 3.4)
            case .glow:
                stroke(NotchKaraokeShowArt.neon(hue).opacity(glow * 0.9), width * 1.9)
            case .core:
                stroke(NotchKaraokeShowArt.neon(hue).opacity(glow), width)
                stroke(NotchKaraokeShowArt.pale(hue).opacity(glow), width * 0.5)
            }
        }

        /// A small round lamp.
        private func spot(at middle: CGPoint, radius: CGFloat, hue: Double?, glow: Double, _ pass: Pass,
                          in context: inout GraphicsContext) {
            guard glow > 0.01 else { return }
            switch pass {
            case .halo:
                context.fill(Path(ellipseIn: disc(at: middle, radius: radius * 2.8)),
                             with: .color(NotchKaraokeShowArt.neon(hue).opacity(glow * 0.7)))
            case .glow:
                context.fill(Path(ellipseIn: disc(at: middle, radius: radius * 1.5)),
                             with: .color(NotchKaraokeShowArt.neon(hue).opacity(glow)))
            case .core:
                context.fill(Path(ellipseIn: disc(at: middle, radius: radius)), with: .color(Color.white.opacity(glow)))
            }
        }

        /// A glint: four fine points, as light caught on something.
        private func glint(at middle: CGPoint, radius: CGFloat, turn: CGFloat, hue: Double?, glow: Double, _ pass: Pass,
                           in context: inout GraphicsContext) {
            guard glow > 0.01, radius > 0.5 else { return }
            if pass == .halo {
                context.fill(Path(ellipseIn: disc(at: middle, radius: radius * 0.9)),
                             with: .color(NotchKaraokeShowArt.neon(hue).opacity(glow * 0.6)))
                return
            }
            let reach = pass == .glow ? radius * 1.1 : radius
            // Up and down it reaches further than across.
            func tip(_ corner: Int) -> CGPoint {
                let angle = turn + CGFloat(corner) * .pi / 2
                let long = corner % 2 == 0 ? reach : reach * 0.7
                return CGPoint(x: middle.x + sin(angle) * long, y: middle.y - cos(angle) * long)
            }
            var path = Path()
            path.move(to: tip(0))
            for corner in 0..<4 {
                // Each side is drawn in toward the middle, so the points are fine.
                let between = turn + (CGFloat(corner) + 0.5) * .pi / 2
                let pull = CGPoint(x: middle.x - sin(between) * reach * 0.3, y: middle.y + cos(between) * reach * 0.3)
                path.addQuadCurve(to: tip(corner + 1), control: pull)
            }
            path.closeSubpath()
            context.fill(path, with: .color((pass == .glow ? NotchKaraokeShowArt.neon(hue) : Color.white).opacity(glow)))
        }

        private func star(at middle: CGPoint, radius: CGFloat, turn: CGFloat) -> Path {
            var path = Path()
            for corner in 0..<10 {
                let angle = turn - .pi / 2 + CGFloat(corner) * .pi / 5
                let reach = corner % 2 == 0 ? radius : radius * 0.46
                let point = CGPoint(x: middle.x + cos(angle) * reach, y: middle.y + sin(angle) * reach)
                if corner == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            return path
        }

        private func disc(at middle: CGPoint, radius: CGFloat) -> CGRect {
            CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)
        }
    }
}
