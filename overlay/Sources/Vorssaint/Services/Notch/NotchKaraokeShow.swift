// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What goes off for a finished take, in neon: one act drawn for that take
/// from the few there are, and more of them at once the better it was. It
/// is laid out once from the take's stars and a seed, and every frame is
/// read from that plan. Each act is one composed piece in the show's two
/// colours, mirrored about its middle, and nothing in it is scattered.
/// Times are in seconds and distances in points, down and to the right:
/// from where the take's points stand for the fireworks, the stars and
/// the rays, which are about the points, and from the middle of the
/// island's top edge for the lamps, the floor and the paper, which are
/// about the island.
struct NotchKaraokeShow: Equatable {
    typealias Side = NotchKaraokeFirework.Side

    enum Act: Int, CaseIterable {
        /// Bursts of sparks.
        case fireworks
        /// Stars hung up as signs, glints about them and, for the best
        /// takes, stars shot across behind them.
        case stars
        /// Lamps beside the island in pairs, crossing their beams.
        case lights
        /// Tubes of light set out round the points like a rising sun, lit
        /// one after the other, with a lamp between each two.
        case rays
        /// A lit floor under the island, running away from the eye.
        case floor
        /// Paper shot out from both ends of the island.
        case confetti
    }

    struct Outline: Equatable {
        let at: Double
        let life: Double
        let x: Double
        let y: Double
        let size: Double
        /// How far it hangs off straight.
        let tilt: Double
        let hue: Double
        /// The colour of the smaller star inside it, where there is room.
        let inner: Double?
    }

    struct Glint: Equatable {
        let at: Double
        let life: Double
        let x: Double
        let y: Double
        let size: Double
        let hue: Double
    }

    struct Comet: Equatable {
        let at: Double
        let life: Double
        /// Where it sets out, how far it goes, and how far its path bows.
        let x: Double
        let y: Double
        let dx: Double
        let dy: Double
        let bow: Double
        let hue: Double
    }

    struct Beam: Equatable {
        let at: Double
        let life: Double
        /// Which lamp: the first, second or third out from the island, left
        /// of it when negative.
        let slot: Int
        /// Where it points, from straight down and to the right, and how
        /// far and how fast it sweeps about that.
        let lean: Double
        let sweep: Double
        let rate: Double
        let phase: Double
        let length: Double
        let hue: Double
    }

    struct Ray: Equatable {
        let at: Double
        let life: Double
        /// Which way it points, from the right and round through down.
        let angle: Double
        /// How far from the points it starts, and how long it is.
        let from: Double
        let length: Double
        let hue: Double
    }

    struct Bulb: Equatable {
        let at: Double
        let life: Double
        let angle: Double
        let reach: Double
        /// Lit while its neighbours are dark, and dark while they are lit.
        let odd: Bool
        let hue: Double
    }

    struct Floor: Equatable {
        let at: Double
        let columns: Int
        let rows: Int
        /// When each wave sets out from the middle of its far edge.
        let waves: [Double]
        let end: Double
    }

    struct Piece: Equatable {
        enum Kind: Int, CaseIterable { case slip, disc, ribbon }

        let at: Double
        let life: Double
        /// Which end of the island it is shot from: left when negative.
        let way: Double
        let vx: Double
        let vy: Double
        let size: Double
        let kind: Kind
        /// How fast it flips over, and how fast it turns.
        let spin: Double
        let turn: Double
        /// Which of the show's colours it is, or nil for white.
        let tone: Int?
        /// Nearer the eye above one: larger, and falling faster.
        let depth: Double
    }

    let stars: Int
    let side: Side
    /// The acts that play, the take's own first.
    let acts: [Act]
    /// The colours all of it is lit in, as turns of the colour wheel: the
    /// two its tubes are, and one for what is picked out.
    let palette: [Double]
    let firework: NotchKaraokeFirework?
    let outlines: [Outline]
    let glints: [Glint]
    let comets: [Comet]
    let beams: [Beam]
    let rays: [Ray]
    let bulbs: [Bulb]
    let floor: Floor?
    let confetti: [Piece]
    /// When the last of it has gone out.
    let duration: Double

    /// Pairs of colours that signs are made in, and a third that sits
    /// well with both.
    static let neon: [[Double]] = [
        [0.92, 0.52, 0.13],
        [0.76, 0.11, 0.93],
        [0.53, 0.86, 0.14],
        [0.61, 0.94, 0.49],
        [0.04, 0.89, 0.13],
        [0.45, 0.77, 0.94],
    ]
    /// One act for a take that barely was one, two for a good one and three for the best.
    private static let playing = [1, 1, 2, 2, 3]
    /// The points, with room about them: half as wide and half as tall.
    private static let card = (across: 80.0, down: 50.0)
    /// How far the lit edge of a floor's wave travels in a second, in tiles.
    static let wave = 9.0
    /// How long each step of a floor's pattern lasts.
    static let step = 0.34

    /// The show of the take with these stars. `chosen` names its acts, for
    /// looking at one of them; without it they are drawn with the seed.
    init(stars: Int, seed: UInt64, acts chosen: [Act]? = nil) {
        var random = NotchKaraokeRandom(state: seed ^ 0x5DEE_CE66_D1CE_4E5B)
        let stars = max(1, min(5, stars))
        let tier = stars - 1
        self.stars = stars
        side = Side.allCases[random.below(Side.allCases.count)]
        var order = Act.allCases
        for index in stride(from: order.count - 1, to: 0, by: -1) { order.swapAt(index, random.below(index + 1)) }
        let acts = chosen ?? Array(order.prefix(Self.playing[tier]))
        self.acts = acts
        let palette = Self.neon[random.below(Self.neon.count)]
        self.palette = palette
        // Everything is laid out one way or the other way round.
        let flip: Double = random.below(2) == 0 ? 1 : -1

        var outlines: [Outline] = []
        var glints: [Glint] = []
        var comets: [Comet] = []
        var beams: [Beam] = []
        var rays: [Ray] = []
        var bulbs: [Bulb] = []
        var floor: Floor?
        var confetti: [Piece] = []
        var firework: NotchKaraokeFirework?
        for (turn, act) in acts.enumerated() {
            // Each act comes in a beat after the one before it.
            let start = Double(turn) * 0.22
            switch act {
            case .fireworks:
                firework = NotchKaraokeFirework(stars: stars, seed: seed)
            case .stars:
                // Hung where a sign-writer would hang them: the largest low
                // on one side, the next across from it, the rest between.
                let hung: [(x: Double, y: Double, size: Double, tilt: Double)] = [
                    (-98, 48, 30, -0.26), (106, 26, 19, 0.22), (60, 84, 12, 0.5), (-152, 0, 13, 0.3), (154, 74, 24, -0.18),
                ]
                let life = [1.3, 1.6, 2.0, 2.3, 2.6][tier]
                for (index, star) in hung.prefix(stars).enumerated() {
                    outlines.append(Outline(at: start + Double(index) * 0.13, life: life - Double(index) * 0.08,
                                            x: flip * star.x + random.between(-5, 5), y: star.y + random.between(-4, 4),
                                            size: star.size, tilt: flip * star.tilt + random.between(-0.07, 0.07),
                                            hue: palette[index % 2], inner: star.size >= 19 ? palette[(index + 1) % 2] : nil))
                }
                // Glints come and go about them, no two in one place.
                let count = [2, 4, 6, 8, 12][tier]
                let first = random.between(0, 2 * .pi)
                for index in 0..<count {
                    let angle = first + Double(index) * 2.399963
                    let far = 96 + 124 * (Double(index) + 0.5) / Double(count)
                    let x = cos(angle) * far
                    var y = max(-24, min(140, 34 + sin(angle) * far * 0.62))
                    // Beside the points or under them, never behind them.
                    if abs(x) < 76, y < 50 { y = 50 + (50 - y) * 0.7 }
                    glints.append(Glint(at: start + 0.15 + random.between(0, life - 0.7), life: random.between(0.45, 0.8),
                                        x: x, y: y, size: random.between(5, 10.5), hue: palette[index % 3]))
                }
                for index in 0..<[0, 0, 1, 2, 3][tier] {
                    let way = index % 2 == 0 ? flip : -flip
                    comets.append(Comet(at: start + 0.3 + Double(index) * 0.5, life: random.between(0.55, 0.7),
                                        x: -way * random.between(236, 262), y: -34 + Double(index) * 16,
                                        dx: way * random.between(300, 340), dy: 150 - Double(index) * 18,
                                        bow: random.between(18, 30), hue: palette[index % 2]))
                }
            case .lights:
                // The first pair cross under the island, the second look
                // away from it, the third straight down.
                let set: [(lean: Double, rate: Double, phase: Double)] = [(0.30, 2.6, 0), (-0.22, 3.4, 1.6), (0.05, 2.1, 3.1)]
                let shift = random.between(0, 2 * .pi)
                for (index, lamp) in set.prefix([1, 2, 2, 3, 3][tier]).enumerated() {
                    let lean = lamp.lean + random.between(-0.06, 0.06)
                    let sweep = random.between(0.26, 0.36)
                    let rate = lamp.rate * random.between(0.9, 1.1)
                    let length = random.between(260, 330)
                    // What the left lamp does, the right one does in a mirror.
                    for way in [-1.0, 1.0] {
                        beams.append(Beam(at: start + Double(index) * 0.12, life: [1.4, 1.6, 2.0, 2.4, 2.8][tier],
                                          slot: Int(way) * (index + 1), lean: -way * lean, sweep: -way * sweep, rate: rate,
                                          phase: lamp.phase + shift, length: length, hue: palette[index % 2]))
                    }
                }
            case .rays:
                let count = [12, 16, 20, 24, 28][tier]
                let long = [40.0, 48, 56, 64, 72][tier]
                let life = [1.2, 1.5, 1.9, 2.2, 2.6][tier]
                let round = random.between(0, 2 * .pi)
                for index in 0..<count {
                    // Evenly round, by turns long and short, lit in a chase.
                    let angle = 2 * Double.pi * (Double(index) + 0.5) / Double(count)
                    let across = cos(angle) / Self.card.across
                    let down = sin(angle) / Self.card.down
                    let from = 1 / (across * across + down * down).squareRoot()
                    var after = (angle - round) / (2 * .pi)
                    after -= after.rounded(.down)
                    let short = index % 2 == 1
                    rays.append(Ray(at: start + after * 0.32, life: life, angle: angle, from: from,
                                    length: short ? long * 0.5 : long, hue: palette[short ? 1 : 0]))
                    guard stars >= 3, short else { continue }
                    bulbs.append(Bulb(at: start + 0.36, life: life - 0.4, angle: angle, reach: from + long - 3,
                                      odd: index % 4 == 1, hue: palette[2]))
                }
            case .floor:
                let waves = (0..<[1, 1, 2, 3, 4][tier]).map { start + 0.1 + Double($0) * 0.42 }
                floor = Floor(at: start, columns: 12, rows: [4, 5, 5, 6, 6][tier], waves: waves,
                              end: (waves.last ?? start) + 1.5)
            case .confetti:
                let count = [16, 28, 42, 56, 72][tier]
                for index in 0..<count {
                    let kind = Piece.Kind.allCases[random.below(Piece.Kind.allCases.count)]
                    let depth = random.between(0.7, 1.3)
                    let tone = random.below(4)
                    // The best takes are given a second salvo.
                    let salvo = stars == 5 && index >= count * 2 / 3 ? 0.55 : 0
                    confetti.append(Piece(at: start + salvo + random.between(0, 0.14), life: random.between(1.5, 2.0),
                                          way: index % 2 == 0 ? -1 : 1, vx: random.between(150, 560) * depth,
                                          vy: random.between(20, 190), size: random.between(5, 8.5) * depth, kind: kind,
                                          spin: random.between(4, 10), turn: random.between(-3, 3),
                                          tone: tone < 3 ? tone : nil, depth: depth))
                }
            }
        }
        self.firework = firework
        self.outlines = outlines
        self.glints = glints
        self.comets = comets
        self.beams = beams
        self.rays = rays
        self.bulbs = bulbs
        self.floor = floor
        self.confetti = confetti
        var ends: [Double] = [firework?.duration ?? 0, floor?.end ?? 0]
        ends += outlines.map { $0.at + $0.life }
        ends += glints.map { $0.at + $0.life }
        ends += comets.map { $0.at + $0.life }
        ends += beams.map { $0.at + $0.life }
        ends += rays.map { $0.at + $0.life }
        ends += bulbs.map { $0.at + $0.life }
        ends += confetti.map { $0.at + $0.life }
        duration = ends.max() ?? 0
    }

    /// How brightly a tube burns `age` into a life of `life`: it catches
    /// with a stutter, as a tube does, burns, and stutters once going out.
    static func lit(_ age: Double, of life: Double) -> Double {
        guard age >= 0, age < life else { return 0 }
        if age < 0.04 { return 1 }
        if age < 0.08 { return 0.12 }
        if age < 0.13 { return 0.9 }
        if age < 0.17 { return 0.3 }
        let left = life - age
        if left < 0.07 { return left / 0.07 * 0.8 }
        if left < 0.12 { return 0.25 }
        return 1
    }

    /// How brightly the tube under the island burns at `time`. It is lit
    /// for the whole show, and more for a take worth more.
    func sign(at time: Double) -> Double {
        Self.lit(time, of: duration) * [0.55, 0.7, 0.85, 1, 1][stars - 1]
    }

    /// A star's sign at `time`: how large, how far turned and how bright,
    /// or nil when it is not lit. It swings a little where it hangs.
    func place(of outline: Outline, at time: Double) -> (size: Double, turn: Double, glow: Double)? {
        let age = time - outline.at
        guard age >= 0, age < outline.life else { return nil }
        let back = min(1, age / 0.24) - 1
        let pop = 1 + 2.70158 * back * back * back + 1.70158 * back * back
        return (outline.size * (0.7 + 0.3 * pop), outline.tilt + 0.05 * sin(age * 2.4 + outline.x), Self.lit(age, of: outline.life))
    }

    /// A glint at `time`: how large, how far turned and how bright, or nil
    /// when it is not out. It opens, turns a little and closes.
    func place(of glint: Glint, at time: Double) -> (size: Double, turn: Double, glow: Double)? {
        let age = time - glint.at
        guard age >= 0, age < glint.life else { return nil }
        let open = sin(.pi * age / glint.life)
        return (glint.size * open.squareRoot(), age * 0.9, min(1, open * 1.5))
    }

    /// Where a shooting star is at `time` and how bright, or nil when it is
    /// not out. Asked a moment earlier, it says where its tail is.
    func place(of comet: Comet, at time: Double) -> (x: Double, y: Double, glow: Double)? {
        let age = time - comet.at
        guard age >= 0, age < comet.life else { return nil }
        let gone = age / comet.life
        // Quick at first and slowing, along a path that bows.
        let along = 1 - (1 - gone) * (1 - gone)
        let bow = comet.bow * sin(.pi * along)
        let far = (comet.dx * comet.dx + comet.dy * comet.dy).squareRoot()
        return (comet.x + comet.dx * along + comet.dy / far * bow, comet.y + comet.dy * along - comet.dx / far * bow,
                min(1, age / 0.05) * min(1, (1 - gone) * 3))
    }

    /// Where a beam points at `time`, from straight down and to the right,
    /// and how bright it is, or nil when its lamp is off.
    func aim(of beam: Beam, at time: Double) -> (angle: Double, glow: Double)? {
        let age = time - beam.at
        guard age >= 0, age < beam.life else { return nil }
        let glow = min(1, age / 0.12) * min(1, (beam.life - age) / 0.4)
        return (beam.lean + beam.sweep * sin(beam.rate * age + beam.phase), glow)
    }

    /// How far from the points a ray starts and ends at `time`, and how
    /// bright it is, or nil when it is not lit. A slow brightness goes
    /// round them all while they burn.
    func place(of ray: Ray, at time: Double) -> (near: Double, far: Double, glow: Double)? {
        let age = time - ray.at
        guard age >= 0, age < ray.life else { return nil }
        let grown = min(1, age / 0.1)
        let round = 0.8 + 0.2 * sin(ray.angle * 2 - age * 6)
        return (ray.from, ray.from + ray.length * (1 - (1 - grown) * (1 - grown)), Self.lit(age, of: ray.life) * round)
    }

    /// How bright a lamp between the rays is at `time`, or nil when it is
    /// off. Each is lit while its neighbours are dark.
    func glow(of bulb: Bulb, at time: Double) -> Double? {
        let age = time - bulb.at
        guard age >= 0, age < bulb.life else { return nil }
        let on = (Int(age * 5.5) + (bulb.odd ? 1 : 0)) % 2 == 0
        return (on ? 1 : 0.16) * min(1, age / 0.08) * min(1, (bulb.life - age) / 0.25)
    }

    /// The corners of one of a floor's tiles: its far edge and its near
    /// one, each from left to right at one height. The floor runs away
    /// from the eye, so its far tiles are small and its lines would meet
    /// behind the island.
    func tile(of floor: Floor, column: Int, row: Int) -> (far: (left: Double, right: Double, y: Double),
                                                         near: (left: Double, right: Double, y: Double)) {
        let top = 176.0, bottom = 318.0, narrow = 150.0, wide = 330.0
        // Each row is half as deep again as the one behind it.
        func edge(_ index: Int) -> Double {
            top + (bottom - top) * (pow(1.5, Double(index)) - 1) / (pow(1.5, Double(floor.rows)) - 1)
        }
        func half(_ y: Double) -> Double { narrow + (wide - narrow) * (y - top) / (bottom - top) }
        let left = Double(column) / Double(floor.columns) * 2 - 1
        let right = Double(column + 1) / Double(floor.columns) * 2 - 1
        let far = edge(row), near = edge(row + 1)
        return ((left * half(far), right * half(far), far), (left * half(near), right * half(near), near))
    }

    /// One tile of the floor at `time`: which of the show's colours it is
    /// lit in and how bright, or nil when the floor is dark. Its tiles are
    /// two colours like a board's squares, lit by turns, and each wave
    /// lights the tiles it passes.
    func light(of floor: Floor, column: Int, row: Int, at time: Double) -> (tone: Int, glow: Double)? {
        guard time >= floor.at, time < floor.end, column >= 0, column < floor.columns, row >= 0, row < floor.rows else { return nil }
        let up = min(1, (time - floor.at) / 0.2) * min(1, (floor.end - time) / 0.4)
        let turn = Int((time - floor.at) / Self.step)
        let tone = (column + row) % 2
        var glow = (column + row + turn) % 2 == 0 ? 0.5 : 0.1
        // From the middle of the far edge, in tiles, a row counting for
        // more than a column as it is deeper than it is wide.
        let across = Double(column) + 0.5 - Double(floor.columns) / 2
        let far = (across * across + Double(row * row) * 2.2).squareRoot()
        for wave in floor.waves where time >= wave {
            let off = (far - Self.wave * (time - wave)) / 1.1
            glow = max(glow, exp(-off * off))
        }
        // Dimmer toward its sides and its far edge, where it gives out.
        let aside = abs(across) / (Double(floor.columns) / 2)
        let fade = (1 - 0.6 * aside * aside) * (0.6 + 0.4 * Double(row + 1) / Double(floor.rows))
        return (tone, glow * up * fade)
    }

    /// A piece of paper at `time`: where it is from the end of the island
    /// it was shot from, how far turned, how much of its face shows as it
    /// flips, and how bright, or nil when it is not out.
    func place(of piece: Piece, at time: Double) -> (x: Double, y: Double, turn: Double, face: Double, glow: Double)? {
        let age = time - piece.at
        guard age >= 0, age < piece.life else { return nil }
        // Shot out, slowed by the air, then fluttering down as paper does.
        let carried = (1 - exp(-1.8 * age)) / 1.8
        let flutter = 9 * sin(age * 5 + piece.spin)
        return (piece.way * (piece.vx * carried + flutter), piece.vy * carried + 58 * age * age.squareRoot() * piece.depth,
                piece.turn * age + piece.spin, cos(piece.spin * age), min(1, age / 0.05) * min(1, (piece.life - age) / 0.35))
    }
}
