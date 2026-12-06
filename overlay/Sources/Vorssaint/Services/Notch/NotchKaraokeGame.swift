// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// The arcade side of a take: points as it is sung, the way a dance game
// counts steps, and what there is to show for it when the song is over. It
// is counted from the same picture the page draws, so it is as kind as that
// picture is. The score a take ends with is still the careful one, and what
// it says decides how much the points are worth in the end.

/// How one stretch of singing landed on the song's notes.
enum NotchKaraokeHit: Int, Codable, CaseIterable {
    case miss, good, great, perfect

    /// What a stretch is worth before its combo multiplies it.
    var worth: Int {
        switch self {
        case .miss: return 0
        case .good: return 40
        case .great: return 70
        case .perfect: return 100
        }
    }
}

/// A take's count so far: plain numbers, for a page to show and a take to keep.
struct NotchKaraokeTally: Equatable, Codable {
    fileprivate(set) var points = 0
    /// Stretches in a row that landed, back to none at a miss.
    fileprivate(set) var combo = 0
    /// The longest that row came to be.
    fileprivate(set) var longest = 0
    /// How many stretches landed each way, by `NotchKaraokeHit.rawValue`.
    fileprivate(set) var hits = [Int](repeating: 0, count: NotchKaraokeHit.allCases.count)
    fileprivate(set) var last: NotchKaraokeHit?
    /// Counts every stretch judged, so the same call twice in a row is two.
    fileprivate(set) var judged = 0
    /// Stretches that landed on the song itself, heard well enough to tell
    /// a voice from it.
    fileprivate(set) var followed = 0

    func count(of hit: NotchKaraokeHit) -> Int { hits[hit.rawValue] }
    /// Whether somebody is singing along: more than one stretch has landed
    /// on the song's own notes. One alone can be the song in the room, and
    /// notes held against the scale say nothing of who is singing.
    var landed: Bool { followed >= NotchKaraokeJudge.joining }
    /// What the next stretch to land is multiplied by.
    var multiplier: Int { Self.multiplier(at: combo) }

    /// A combo is worth more the longer it holds, up to four times.
    static func multiplier(at combo: Int) -> Int {
        combo >= 30 ? 4 : combo >= 15 ? 3 : combo >= 5 ? 2 : 1
    }

    /// A take's points once its score is known. The count is doubled for a
    /// perfect score and left as it is for none, so points gathered on notes
    /// the song merely happened to hold are worth what the score says of
    /// them. A take too short to score has none.
    func total(score: Int?) -> Int {
        guard let score, points > 0 else { return 0 }
        let whole = Double(points) * (1 + Double(max(0, min(100, score))) / 100)
        return Int((whole / 10).rounded()) * 10
    }

    /// One to five, as a take's stars and the size of what goes off for it.
    static func stars(for score: Int) -> Int {
        score >= 90 ? 5 : score >= 75 ? 4 : score >= 60 ? 3 : score >= 40 ? 2 : 1
    }
}

/// Judges the voice a stretch at a time as it is sung.
struct NotchKaraokeJudge {
    /// A stretch is about half a second of one note carried on.
    static let stretch = 16
    /// What is left when a note ends counts if it is at least this long. A
    /// shorter scrap is a consonant or a breath, and is nobody's miss.
    static let least = 8
    /// The stretches on the song's notes that make a voice a singer's.
    static let joining = 2

    private(set) var tally = NotchKaraokeTally()
    private var held: [NotchKaraokeTrace.Point] = []

    /// Takes the moments of voice a picture just gained, oldest first.
    mutating func hear(_ points: [NotchKaraokeTrace.Point]) {
        for point in points {
            if let last = held.last, !NotchKaraokeTrace.carries(last, point) { close() }
            held.append(point)
            if held.count >= Self.stretch { judge() }
        }
    }

    /// The song is over, or the voice has been quiet a while: what is in
    /// hand is judged as it stands.
    mutating func rest() { close() }

    private mutating func close() {
        if held.count >= Self.least { judge() } else { held.removeAll(keepingCapacity: true) }
    }

    private mutating func judge() {
        let on = Float(held.filter(\.on).count) / Float(held.count)
        let off = held.reduce(0) { $0 + abs($1.lean) } / Float(held.count)
        let sure = held.filter(\.sure).count * 2 > held.count
        held.removeAll(keepingCapacity: true)
        let hit: NotchKaraokeHit = on >= 0.9 && off <= 15 ? .perfect : on >= 0.75 ? .great : on >= 0.5 ? .good : .miss
        tally.hits[hit.rawValue] += 1
        tally.last = hit
        tally.judged += 1
        guard hit != .miss else { tally.combo = 0; return }
        if sure { tally.followed += 1 }
        tally.combo += 1
        tally.longest = max(tally.longest, tally.combo)
        tally.points += hit.worth * tally.multiplier
    }
}

/// A take as it is played: the picture of its last seconds and the count
/// kept from it, fed the same moments in the same order.
struct NotchKaraokePlay {
    private(set) var trace = NotchKaraokeTrace()
    private var judge = NotchKaraokeJudge()
    var tally: NotchKaraokeTally { judge.tally }

    mutating func hear(_ glimpse: NotchKaraokeGlimpse) {
        judge.hear(trace.add(glimpse))
    }

    /// The count once nothing more is coming.
    mutating func end() -> NotchKaraokeTally {
        judge.rest()
        return judge.tally
    }
}

/// The best take there has been, kept between launches: its points, its
/// score, and the song it was of. The song's cover is kept beside it.
struct NotchKaraokeBest: Equatable, Codable {
    let points: Int
    let score: Int
    let title: String
    let artist: String
    let date: Date

    var stars: Int { NotchKaraokeTally.stars(for: score) }

    /// Whether a take of `points` takes its place. A tie leaves the first.
    static func isBeaten(_ best: NotchKaraokeBest?, by points: Int) -> Bool {
        points > 0 && points > (best?.points ?? 0)
    }
}

/// The fireworks among what goes off for a finished take: laid out once from
/// its stars and a seed, so each take has its own and every frame of it is
/// drawn from the same plan. Distances are in points and times in seconds.
struct NotchKaraokeFirework: Equatable {
    /// Which side of the island it comes out of.
    enum Side: Int, CaseIterable { case left, right, below }

    struct Burst: Equatable {
        let at: Double
        /// Where it goes off, from where the points stand.
        let x: Double
        let y: Double
        /// Its colour, as a turn of the colour wheel, or nil for white.
        let hue: Double?
        /// A ring thrown out as it goes off.
        let ring: Bool
    }

    struct Spark: Equatable {
        let burst: Int
        /// Seconds after its burst it appears, and how long it lasts.
        let delay: Double
        let life: Double
        let angle: Double
        let speed: Double
        let size: Double
        /// Falls slowly and twinkles, where the others fly out and fade.
        let glitter: Bool
    }

    let stars: Int
    let side: Side
    let bursts: [Burst]
    let sparks: [Spark]
    /// When the last of it has gone out.
    let duration: Double

    init(stars: Int, seed: UInt64) {
        var random = NotchKaraokeRandom(state: seed)
        let stars = max(1, min(5, stars))
        self.stars = stars
        side = Side.allCases[Int(random.next() % UInt64(Side.allCases.count))]
        // One puff for a take that barely was one, a finale for a great one.
        let count = [1, 1, 2, 3, 5][stars - 1]
        let each = [16, 36, 44, 52, 60][stars - 1]
        let speed = [(50.0, 90.0), (80, 135), (90, 150), (100, 170), (110, 190)][stars - 1]
        let life = [0.8, 1.1, 1.2, 1.35, 1.5][stars - 1]
        let palette: [Double?] = stars == 1 ? [nil] : stars == 2 ? [0.58]
            : stars == 3 ? [0.58, 0.36] : stars == 4 ? [0.12, 0.92, 0.5] : []
        var bursts: [Burst] = []
        var sparks: [Spark] = []
        for index in 0..<count {
            let first = index == 0
            let hue: Double? = palette.isEmpty ? random.unit() : palette[index % palette.count]
            bursts.append(Burst(at: Double(index) * (stars == 5 ? 0.27 : 0.32),
                                x: first ? 0 : random.between(-120, 120), y: first ? 0 : random.between(-30, 50),
                                hue: hue, ring: stars == 5 || (stars == 4 && first)))
            for _ in 0..<each {
                sparks.append(Spark(burst: index, delay: 0, life: life * random.between(0.7, 1.15),
                                    angle: random.between(0, 2 * .pi), speed: random.between(speed.0, speed.1),
                                    size: random.between(2.2, stars >= 4 ? 4.4 : 3.6), glitter: false))
            }
        }
        // Glitter drifts down after the best of them.
        if stars >= 4 {
            for _ in 0..<(stars == 5 ? 60 : 20) {
                sparks.append(Spark(burst: Int(random.next() % UInt64(count)), delay: random.between(0.25, 0.9),
                                    life: random.between(1.0, 1.7), angle: random.between(0, 2 * .pi),
                                    speed: random.between(15, 80), size: random.between(1.6, 2.8), glitter: true))
            }
        }
        self.bursts = bursts
        self.sparks = sparks
        duration = sparks.map { bursts[$0.burst].at + $0.delay + $0.life }.max() ?? 0
    }

    /// Where a spark is at `time` into the firework, from where the points
    /// stand, and how much of it is left to see, or nil when it is not out.
    func place(of spark: Spark, at time: Double) -> (x: Double, y: Double, glow: Double)? {
        let burst = bursts[spark.burst]
        let age = time - burst.at - spark.delay
        guard age >= 0, age < spark.life else { return nil }
        // Thrown out fast and slowed by the air, then falling.
        let drag = spark.glitter ? 1.2 : 2.6
        let reach = spark.speed * (1 - exp(-drag * age)) / drag * (spark.glitter ? 1 : 2.2)
        let fall = (spark.glitter ? 26 : 34) * age * age
        let left = 1 - age / spark.life
        let twinkle = spark.glitter ? 0.55 + 0.45 * sin(age * 31 + spark.angle * 7) : 1
        // Bright for most of its life, and gone over the last of it.
        return (burst.x + cos(spark.angle) * reach, burst.y + sin(spark.angle) * reach + fall,
                max(0, min(1, left * 2)) * twinkle)
    }

    /// The flash a burst goes off with: how wide at `time`, and how much of
    /// it is left, or nil once it is gone.
    func flash(of burst: Burst, at time: Double) -> (radius: Double, glow: Double)? {
        let age = time - burst.at
        guard age >= 0, age < 0.18 else { return nil }
        return (8 + 220 * age, (1 - age / 0.18) * 0.5)
    }

    /// How far a burst's ring has spread at `time`, and how much of it is
    /// left, or nil when it has none out.
    func ring(of burst: Burst, at time: Double) -> (radius: Double, glow: Double)? {
        let age = time - burst.at
        guard burst.ring, age >= 0, age < 0.6 else { return nil }
        return (16 + 150 * age, (1 - age / 0.6) * 0.7)
    }

}

/// The same every time for the same seed, on any Mac.
private struct NotchKaraokeRandom {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
    mutating func below(_ count: Int) -> Int { Int(next() % UInt64(max(1, count))) }
}

/// What goes off for a finished take, in neon: one act drawn for that take
/// from the few there are, and more of them at once the better it was. It
/// is laid out once from the take's stars and a seed, and every frame is
/// read from that plan. Distances are in points from where the take's
/// points stand, down and to the right, and times in seconds.
struct NotchKaraokeShow: Equatable {
    typealias Side = NotchKaraokeFirework.Side

    enum Act: Int, CaseIterable {
        /// Bursts of sparks.
        case fireworks
        /// Stars drawn as outlines of light, switched on like signs.
        case stars
        /// Lamps beside the island, sweeping their beams over the desktop.
        case lights
        /// Streaks of light shot out from the points in every direction.
        case streaks
        /// A floor of small lights under the points, with waves across it.
        case floor
        /// Paper thrown up from the points, tumbling as it falls.
        case confetti
    }

    struct Outline: Equatable {
        let at: Double
        let life: Double
        let x: Double
        let y: Double
        let size: Double
        /// Turns a second, and points a second it drifts upward.
        let spin: Double
        let rise: Double
        /// Five for a star, four for a glint.
        let points: Int
        let hue: Double
        /// How many times its size it grows by in a second: none for a
        /// star that hangs in the air, a few for one thrown out from the
        /// points like a ring.
        var swell = 0.0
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

    struct Streak: Equatable {
        let at: Double
        let life: Double
        /// Which way it flies, from the right and round through down.
        let angle: Double
        /// How far from the points it starts and ends, and how long it is.
        let from: Double
        let reach: Double
        let length: Double
        let hue: Double
        /// Flies sideways, with an arrowhead at its front.
        let head: Bool
    }

    struct Floor: Equatable {
        let at: Double
        let columns: Int
        let rows: Int
        /// When each wave sets out from the points.
        let waves: [Double]
        let hue: Double
        let end: Double
    }

    struct Piece: Equatable {
        let at: Double
        let life: Double
        let vx: Double
        let vy: Double
        let width: Double
        let height: Double
        /// How fast it flips over, and how fast it turns.
        let spin: Double
        let turn: Double
        let hue: Double
    }

    let stars: Int
    let side: Side
    /// The acts that play, the take's own first.
    let acts: [Act]
    /// The few colours all of it is lit in, as turns of the colour wheel.
    let palette: [Double]
    let firework: NotchKaraokeFirework?
    let outlines: [Outline]
    let beams: [Beam]
    let streaks: [Streak]
    let floor: Floor?
    let confetti: [Piece]
    /// When the last of it has gone out.
    let duration: Double

    /// The colours neon signs come in.
    private static let neon = [0.44, 0.52, 0.76, 0.88, 0.95, 0.15, 0.28]
    /// One act for a take that barely was one, two for a good one and three for the best.
    private static let playing = [1, 1, 2, 2, 3]
    /// How far the lit edge of a floor's wave travels in a second.
    static let wave = 260.0

    init(stars: Int, seed: UInt64) {
        var random = NotchKaraokeRandom(state: seed ^ 0x5DEE_CE66_D1CE_4E5B)
        let stars = max(1, min(5, stars))
        let tier = stars - 1
        self.stars = stars
        side = Side.allCases[random.below(Side.allCases.count)]
        var order = Act.allCases
        for index in stride(from: order.count - 1, to: 0, by: -1) { order.swapAt(index, random.below(index + 1)) }
        let acts = Array(order.prefix(Self.playing[tier]))
        self.acts = acts
        let first = random.below(Self.neon.count)
        let palette = (0..<3).map { Self.neon[(first + $0 * 2) % Self.neon.count] }
        self.palette = palette

        var outlines: [Outline] = []
        var beams: [Beam] = []
        var streaks: [Streak] = []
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
                for index in 0..<[3, 5, 7, 9, 12][tier] {
                    let x = random.between(-230, 230)
                    var y = random.between(-34, 150)
                    // Clear of the points themselves.
                    if abs(x) < 104, abs(y) < 46 { y = random.between(52, 120) }
                    outlines.append(Outline(at: start + Double(index) * 0.07 + random.between(0, 0.05),
                                            life: random.between(1.1, stars >= 4 ? 1.9 : 1.6), x: x, y: y,
                                            size: random.between(11, stars >= 4 ? 34 : 26), spin: random.between(-2.2, 2.2),
                                            rise: random.between(8, 30), points: random.below(4) == 0 ? 4 : 5,
                                            hue: palette[index % palette.count]))
                }
                // And the largest of them are thrown out from the points.
                for index in 0..<[0, 1, 1, 2, 3][tier] {
                    outlines.append(Outline(at: start + Double(index) * 0.3, life: 0.85, x: 0, y: 0, size: 46,
                                            spin: index % 2 == 0 ? 0.5 : -0.5, rise: 0, points: 5,
                                            hue: palette[index % palette.count], swell: 4.4))
                }
            case .lights:
                for index in 0..<[2, 4, 4, 6, 6][tier] {
                    let way: Double = index % 2 == 0 ? -1 : 1
                    let slot = index / 2 + 1
                    beams.append(Beam(at: start + Double(slot - 1) * 0.1, life: [1.4, 1.6, 2.0, 2.4, 2.8][tier],
                                      slot: way < 0 ? -slot : slot, lean: way * random.between(0.2, 0.45),
                                      sweep: random.between(0.18, 0.38), rate: random.between(2.2, 3.6),
                                      phase: random.between(0, 2 * .pi), length: random.between(200, 290),
                                      hue: palette[index % palette.count]))
                }
            case .streaks:
                let count = [10, 12, 14, 16, 20][tier]
                for volley in 0..<[1, 1, 2, 2, 3][tier] {
                    for index in 0..<count {
                        let angle = 2 * Double.pi * (Double(index) + random.between(-0.3, 0.3)) / Double(count)
                        // From the edge of the points, which are wider than tall.
                        let across = cos(angle) / 92
                        let down = sin(angle) / 44
                        let from = 1 / (across * across + down * down).squareRoot() + 6
                        streaks.append(Streak(at: start + Double(volley) * 0.45 + random.between(0, 0.08),
                                              life: random.between(0.55, 0.85), angle: angle, from: from,
                                              reach: min(280, from + random.between(110, 190)), length: random.between(34, 80),
                                              hue: palette[(index + volley) % palette.count], head: abs(sin(angle)) < 0.2))
                    }
                }
            case .floor:
                let waves = (0..<[1, 1, 2, 3, 4][tier]).map { start + 0.1 + Double($0) * 0.42 }
                floor = Floor(at: start, columns: 19, rows: [5, 6, 7, 8, 8][tier], waves: waves, hue: palette[0],
                              end: (waves.last ?? start) + 1.5)
            case .confetti:
                for _ in 0..<[18, 30, 44, 60, 80][tier] {
                    confetti.append(Piece(at: start + random.between(0, 0.18), life: random.between(1.3, 2.0),
                                          vx: random.between(-420, 420), vy: random.between(-300, -110),
                                          width: random.between(4.5, 8), height: random.between(8, 13),
                                          spin: random.between(4, 11), turn: random.between(-3, 3),
                                          hue: Self.neon[random.below(Self.neon.count)]))
                }
            }
        }
        self.firework = firework
        self.outlines = outlines
        self.beams = beams
        self.streaks = streaks
        self.floor = floor
        self.confetti = confetti
        var ends: [Double] = [firework?.duration ?? 0, floor?.end ?? 0]
        ends += outlines.map { $0.at + $0.life }
        ends += beams.map { $0.at + $0.life }
        ends += streaks.map { $0.at + $0.life }
        ends += confetti.map { $0.at + $0.life }
        duration = ends.max() ?? 0
    }

    /// A star's outline at `time`: where, how large, how far turned and how
    /// bright, or nil when it is not lit. It comes on with a flicker, as a
    /// sign does, and a little too large before it settles.
    func place(of outline: Outline, at time: Double) -> (x: Double, y: Double, size: Double, turn: Double, glow: Double)? {
        let age = time - outline.at
        guard age >= 0, age < outline.life else { return nil }
        let back = min(1, age / 0.22) - 1
        let pop = 1 + 2.70158 * back * back * back + 1.70158 * back * back
        let flicker = age < 0.18 && Int(age * 40) % 2 == 1 ? 0.35 : 1
        let glow = min(1, (outline.life - age) / 0.35) * flicker
        return (outline.x, outline.y - outline.rise * age, outline.size * pop * (1 + outline.swell * age),
                outline.spin * age, glow)
    }

    /// Where a beam points at `time`, from straight down and to the right,
    /// and how bright it is, or nil when its lamp is off.
    func aim(of beam: Beam, at time: Double) -> (angle: Double, glow: Double)? {
        let age = time - beam.at
        guard age >= 0, age < beam.life else { return nil }
        let glow = min(1, age / 0.12) * min(1, (beam.life - age) / 0.4)
        return (beam.lean + beam.sweep * sin(beam.rate * age + beam.phase), glow)
    }

    /// How far from the points a streak's back and front are at `time`, and
    /// how bright it is, or nil when it is not out. Fast away from the
    /// points, slowing and shortening as it fades.
    func place(of streak: Streak, at time: Double) -> (near: Double, far: Double, glow: Double)? {
        let age = time - streak.at
        guard age >= 0, age < streak.life else { return nil }
        let left = 1 - age / streak.life
        let far = streak.from + (streak.reach - streak.from) * (1 - left * left * left)
        return (max(streak.from, far - streak.length * (0.5 + left / 2)), far, min(1, age / 0.06) * min(1, left * 2.2))
    }

    /// One light of the floor at `time`: where it is, how large, its colour
    /// and how bright, or nil when it is dark. The floor lies away from the
    /// eye, so its rows widen as they come nearer, and each wave lights the
    /// lights it passes.
    func light(of floor: Floor, column: Int, row: Int, at time: Double)
        -> (x: Double, y: Double, size: Double, hue: Double, glow: Double)? {
        guard time >= floor.at, time < floor.end else { return nil }
        let depth = Double(row)
        let x = (Double(column) - Double(floor.columns - 1) / 2) * (11 + depth * 2.2)
        let y = 54 + depth * (9 + depth * 1.5)
        let far = (x * x + y * y).squareRoot()
        // A shimmer runs across it while it is up, and it is bright where
        // a wave is passing.
        let up = min(1, (time - floor.at) / 0.2) * min(1, (floor.end - time) / 0.4)
        let shimmer = max(0, sin(time * 7 + Double(column) * 0.9 - depth * 0.6))
        var glow = 0.12 + 0.3 * shimmer * shimmer
        for wave in floor.waves where time >= wave {
            let off = (far - Self.wave * (time - wave)) / 30
            glow = max(glow, exp(-off * off))
        }
        let hue = floor.hue + far / 700 + time * 0.12
        return (x, y, 3 + depth * 0.45, hue - hue.rounded(.down), glow * up)
    }

    /// A piece of paper at `time`: where, how far turned, how much of its
    /// face shows as it flips, and how bright, or nil when it is not out.
    func place(of piece: Piece, at time: Double) -> (x: Double, y: Double, turn: Double, face: Double, glow: Double)? {
        let age = time - piece.at
        guard age >= 0, age < piece.life else { return nil }
        // Thrown, slowed by the air, then fluttering down.
        let carried = (1 - exp(-2 * age)) / 2
        return (piece.vx * carried + 9 * sin(age * 5 + piece.spin), piece.vy * carried + 70 * age * age,
                piece.turn * age + piece.spin, cos(piece.spin * age), min(1, (piece.life - age) / 0.3))
    }
}
