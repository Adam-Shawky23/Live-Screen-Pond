import Foundation
import simd

/// A soft round light on the water.
public struct Spotlight { public internal(set) var pos = V2(), radius: Float = 160, power: Float = 0 }

/// The show for "Love Me Not": the pond goes dark and spotlights follow a few fish.
/// Time here is counted in steps. A step lasts four beats of the music in the quiet opening and two beats after it,
/// so everything is slow but still lands on a beat.
struct Cinema {
    enum Scene: CaseIterable { case alone, loveMe, petals, chase, wings, three, mirror, galaxy }
    static let length: Float = 20     // steps per scene
    static let opening: Float = 32    // beats of the quiet opening
    static let buildUp: Float = 100   // beats until the moves are at their fullest
    var number = -1
    var clock: Float = 0, rate: Float = 1.9, lastBeats = Double.nan   // steps so far, and beats per second
    var heard: Float = 0, pace: Float = 0.25, nudge: Float = 0                          // beats since the show began, and steps per beat
    /// Grows from a whisper to full size as the song goes on.
    var energy: Float { 0.3 + 0.7 * Self.ease(heard / Self.buildUp) }
    var roles: [Int] = [], spins: [Float] = []                        // which part each fish has (0 is the star), and how far it has spun
    var lights = [Spotlight](repeating: Spotlight(), count: 3)

    /// `heading` nil means: look where you swim. `spin` is added on top, in radians.
    struct Pose { var pos = V2(), heading: Float?, lift: Float = 0, spin: Float = 0 }

    static func scene(_ n: Int) -> Scene { Scene.allCases[n % Scene.allCases.count] }
    static func stars(_ s: Scene) -> Int { switch s { case .alone, .petals, .galaxy, .wings, .mirror: 1; case .loveMe: 2; case .three: 3; case .chase: 0 } }

    private static func at(_ a: Float, _ r: Float) -> V2 { V2(cos(a), sin(a)) * r }
    static func ease(_ x: Float) -> Float { let c = max(0, min(1, x)); return c * c * (3 - 2 * c) }
    private static func hop(_ x: Float) -> Float { x > 0 && x < 1 ? sin(.pi * x) : 0 }
    /// 1 exactly on the beat, with a quick rise before it and a soft fall after it.
    static func hit(_ t: Float) -> Float { let x = t - t.rounded(.down); return max(exp(-5 * x), ease((x - 0.8) / 0.2)) }
    /// The same for positions: rounder, so nobody is jerked along.
    private static func sway(_ t: Float) -> Float { let c = 0.5 + 0.5 * cos(2 * .pi * (t - 0.08)); return c * c }
    /// Time that surges on every beat and almost rests before the next, so gliding becomes strokes.
    static func stroke(_ t: Float) -> Float { t + 0.55 / (2 * .pi) * sin(2 * .pi * (t - 0.14)) }
    /// Which fish is lit in the chase: first round the circle, then back and forth across it.
    static func lit(_ t: Float, _ n: Int) -> Int { let b = Int(max(0, t)); return (b < 12 ? b : b * (n / 2) + 3) % n }

    /// Where part `k` of `n` is, from the middle, `t` steps into the scene.
    static func pose(_ s: Scene, _ k: Int, _ n: Int, _ t: Float, _ size: V2) -> Pose {
        let pi = Float.pi, H = size.y, W = size.x, stars = Self.stars(s), w = stroke(t), beat = hit(t), bar = t - (t / 4).rounded(.down) * 4
        /// One full turn, starting `from` beats into every `every` beats.
        func turns(every: Float, from: Float, lasting: Float) -> Float {
            let x = t - (t / every).rounded(.down) * every
            return 2 * pi * ((t / every).rounded(.down) + ease((x - from) / lasting))
        }
        /// The others swim a wide circle in the dark. A small leap runs round it.
        func shadows(_ j: Int, of m: Int, _ way: Float) -> Pose {
            let a = Float(j) * 2 * pi / Float(max(1, m)) + way * w * pi / 36
            return Pose(pos: V2(cos(a) * min(W * 0.39, H * 0.66), sin(a) * H * 0.37), lift: 0.10 * beat + 0.35 * hop(bar - Float(j % 4)))
        }
        switch s {
        case .alone:     // a figure of eight, with a leaping pirouette at the end of every 8 beats
            if k == 0 {
                let x = t - (t / 8).rounded(.down) * 8
                return Pose(pos: V2(0.19 * H * sin(pi * w / 8), 0.085 * H * sin(pi * w / 4)), lift: 0.18 * beat + 0.55 * hop((x - 6) / 2), spin: turns(every: 8, from: 6, lasting: 2))
            }
            return shadows(k - 1, of: n - 1, 1)
        case .loveMe:    // face to face: they come closer step by step, almost touch, then burst apart with a spin
            if k < 2 {
                let x = t - (t / 8).rounded(.down) * 8, near = x < 2 ? 1 - ease(x / 2) : ease((stroke(x) - 3) / 4)
                let a = pi * w / 10 + Float(k) * pi
                return Pose(pos: at(a, H * (0.185 - 0.105 * near)), heading: a + pi, lift: 0.16 * beat + 0.45 * hop(x / 2), spin: (k == 0 ? 1 : -1) * turns(every: 8, from: 0, lasting: 2))
            }
            return shadows(k - 2, of: n - 2, -1)
        case .petals:    // loves me, loves me not: one petal leaves on every beat, then the flower blooms again
            if k == 0 { return Pose(heading: -pi / 2 + pi * w / 16, lift: 0.14 * beat + 0.4 * hop((t - 17) / 2)) }
            let m = n - 1, j = k - 1, order = j * 2 < m ? j * 2 : j * 2 - m + (m % 2 == 0 ? 1 : 0)   // every other petal first
            let leave = 3 + Float(order) * 8 / Float(max(1, m)), away = ease((t - leave) / 4) * (1 - ease((t - 14) / 5))
            let a = Float(j) * 2 * pi / Float(max(1, m)) + pi * w / 32, home = at(a, H * (0.145 + 0.012 * Self.sway(t))), gone = V2(cos(a) * min(W * 0.39, H * 0.66), sin(a) * H * 0.37)
            return Pose(pos: home + (gone - home) * away, heading: away < 0.02 || (t < 14 && away < 0.98) ? a : nil, lift: 0.08 * beat + 0.45 * hop((t - leave) / 2))
        case .chase:     // a circle; the light jumps to another fish on every beat, and that one leaps
            let a = Float(k) * 2 * pi / Float(n) + pi * w / 48, mine = lit(t, n) == k, up = mine ? hop(t - t.rounded(.down)) : 0
            return Pose(pos: at(a, H * (0.29 - 0.045 * up * up)), heading: a + pi + 0.25 * sin(pi * t), lift: 0.75 * up + 0.08 * beat)
        case .wings:     // a wide V like birds; every beat runs from the leader out to the tips
            let row = Float((k + 1) / 2), side: Float = k == 0 ? 0 : k % 2 == 0 ? 1 : -1, rows = Float(max(1, n / 2)), late = t - row * 0.5
            let sway = pi * stroke(late) / 4, width = min(W * 0.36, H * 0.56) / rows
            let p = V2(side * row * width * (1 + 0.10 * sin(pi * w / 8)) + 0.042 * H * sin(sway), -0.17 * H + row * H * 0.055 - 0.022 * H * Self.sway(late))
            let turn = late - (late / 16).rounded(.down) * 16
            return Pose(pos: p, heading: -pi / 2 + 0.32 * cos(sway), lift: 0.30 * hit(late) + 0.4 * hop((turn - 10) / 2), spin: (side < 0 ? -1 : 1) * 2 * pi * ((late / 16).rounded(.down) + ease((turn - 10) / 2)))
        case .three:     // call and answer: one, two, three, then all together
            if k < stars {
                let x = Float(k - 1), way: Float = k == 1 ? -1 : 1
                return Pose(pos: V2(x * min(W * 0.25, H * 0.40), k == 1 ? 0.07 * H : -0.06 * H) + at(way * pi * w / 8 + Float(k) * 2, H * 0.055),
                            lift: 0.8 * hop(bar - Float(k)) + 0.8 * hop(bar - 3), spin: way * turns(every: 4, from: Float(k), lasting: 1.4))
            }
            return shadows(k - stars, of: n - stars, 1)
        case .mirror:    // two rows face each other and slide through like the teeth of a zip
            if k == 0 { return Pose(pos: V2(0, 0.03 * H * sin(pi * w / 4)), heading: -pi / 2, lift: 0.2 + 0.2 * beat, spin: turns(every: 8, from: 4, lasting: 4)) }
            let side: Float = k % 2 == 0 ? 1 : -1, rows = Float(max(1, n / 2)), row = Float((k - 1) / 2), other: Float = (k - 1) / 2 % 2 == 0 ? 1 : -1
            let x = H * (0.35 + 0.13 * other * cos(pi * w / 4)), y = H * 0.62 * ((row + 0.5) / rows - 0.5)
            return Pose(pos: V2(side * x, y), heading: (side > 0 ? pi : 0) + side * 0.22 * sin(pi * t), lift: 0.10 * beat + 0.35 * hop((t - (t / 8).rounded(.down) * 8 - 3 - row * 0.5) / 1.5))
        case .galaxy:    // two long arms turn around one fish, open and close, and a ring of leaps runs outwards
            if k == 0 { return Pose(heading: -pi * w / 12, lift: 0.2 + 0.2 * beat) }
            let step = Float((k + 1) / 2), arm: Float = k % 2 == 0 ? 0 : pi, late = t - step * 0.5
            let a = arm - step * 0.46 + pi * w / 20
            return Pose(pos: at(a, H * (0.088 + 0.045 * step) * (1 + 0.13 * sin(pi * w / 8))), heading: a + pi / 2 + 0.16, lift: 0.08 * beat + 0.45 * hop((late - (late / 4).rounded(.down) * 4) / 1.2))
        }
    }

    /// How bright light `i` is: every light breathes with the beat, and in some scenes takes turns.
    static func flash(_ s: Scene, _ i: Int, _ t: Float) -> Float {
        guard s == .three else { return 0.90 + 0.12 * hit(t) }
        let x = t - (t / 4).rounded(.down) * 4
        return 0.40 + 0.60 * max(hop((x - Float(i) + 0.2) / 1.4), hop((x - 2.9) / 1.1))
    }
}

extension Pond {
    public var spotlights: [Spotlight] { cinema.lights.filter { $0.power > 0.002 } }

    /// Moves everyone through the slow show.
    func glide(_ dt: Float, _ beats: Double) {
        if cinema.lastBeats.isNaN {
            cinema.pace = 0.25; cinema.heard = 0; cinema.nudge = 0
            cinema.clock = Float((beats / 4) - (beats / 4).rounded(.down))
        } else if dt > 0 {
            let tempo = max(1.2, min(2.6, Float(beats - cinema.lastBeats) / dt))
            cinema.rate += (tempo - cinema.rate) * (1 - exp(-dt * 1.5))
            cinema.heard += cinema.rate * dt
            let quiet = cinema.heard < Cinema.opening, goal: Float = quiet ? 0.25 : 0.5
            cinema.pace += (goal - cinema.pace) * (1 - exp(-dt * 0.8))
            // Ease the steps onto the music's beats.
            let music = beats * Double(goal), off = Float(music - music.rounded(.down)) - cinema.clock + cinema.clock.rounded(.down)
            cinema.nudge += (max(-0.5, min(0.5, (off - off.rounded()) * 1.6)) - cinema.nudge) * (1 - exp(-dt * 3))
            cinema.clock += dt * cinema.rate * cinema.pace * (1 + cinema.nudge)
        }
        cinema.lastBeats = beats
        let number = Int(cinema.clock / Cinema.length), t = cinema.clock - Float(number) * Cinema.length
        let s = Cinema.scene(number), n = fish.count, middle = size / 2
        func pose(_ i: Int, _ t: Float) -> Cinema.Pose { Cinema.pose(s, cinema.roles[i], n, t, size) }

        if number != cinema.number {
            cinema.number = number
            cast(s, number)
            let speedNow = cinema.rate * cinema.pace, before = t - dt * speedNow
            for i in fish.indices {   // carry on from where each fish is, at the speed it has
                let p = pose(i, before).pos, v = (pose(i, before + 0.05).pos - p) / 0.05 * speedNow
                fish[i].offset = fish[i].pos - middle - p; fish[i].offsetSpeed = fish[i].velocity - v
                fish[i].isSolo = cinema.roles[i] < Cinema.stars(s)
            }
            cinema.spins = fish.indices.map { pose($0, before).spin }
        }

        let w = 0.4 + 0.6 * min(1, t / 4), beat = Cinema.hit(t), energy = cinema.energy   // sets off gently
        for i in fish.indices {
            var f = fish[i]
            f.offsetSpeed += (-2 * w * f.offsetSpeed - w * w * f.offset) * dt
            f.offset += f.offsetSpeed * dt
            let p = pose(i, t), next = middle + p.pos + f.offset, v = dt > 0 ? (next - f.pos) / dt : V2()
            f.pos = next; f.velocity = v
            let speed = simd_length(v)
            f.speed += (speed - f.speed) * (1 - exp(-dt * 4))
            // Spins go on top of the slow turning.
            let facing = f.heading - cinema.spins[i]
            cinema.spins[i] = p.spin
            var want = facing
            if let h = p.heading, simd_length(f.offset) < 50 { want = h } else if speed > 25 { want = atan2(v.y, v.x) }
            let turn = max(-3, min(3, wrapAngle(want - facing) * 4))
            f.heading = wrapAngle(facing + turn * dt + p.spin)
            animate(&f, turn * 0.7, dt)
            f.swim += dt * 5 * beat * energy   // a kick of the tail on the beat
            // On every step the fins open softly and the body sways to the other side.
            let k = 1 - exp(-dt * 9), open = -0.12 - 0.75 * beat * energy
            f.arms += (V2(open, open) - f.arms) * k
            f.hip += (0.30 * energy * sin(.pi * t + .pi * 0.4) - f.hip) * k
            f.lift += (p.lift * 0.38 * energy - f.lift) * k   // a slow rise towards the light, never a jump
            if s == .chase { f.isSolo = Cinema.lit(t, n) == cinema.roles[i] }
            fish[i] = f
        }
        light(s, t, dt)
    }

    /// A ring on the water from under one of the lit fish.
    public func rippleFromStar() {
        let lit = fish.indices.filter { fish[$0].isSolo }
        guard !lit.isEmpty else { return addRipple(strength: 0.3) }
        addRipple(strength: 0.2 + 0.3 * cinema.energy, at: fish[lit[Int(cinema.clock / 2) % lit.count]].pos)
    }

    /// Picks the stars, a different one each scene, and gives everyone else the nearest place.
    private func cast(_ s: Cinema.Scene, _ number: Int) {
        let n = fish.count, stars = min(n, Cinema.stars(s))
        var free = Array(fish.indices)
        cinema.roles = Array(repeating: 0, count: n)
        for k in 0..<n {
            let spot = size / 2 + Cinema.pose(s, k, n, 0, size).pos
            let pick = k < stars ? free.firstIndex(of: (number * 5 + k * 4 + 1) % n) ?? 0
                                 : free.indices.min { simd_distance(fish[free[$0]].pos, spot) < simd_distance(fish[free[$1]].pos, spot) }!
            cinema.roles[free.remove(at: pick)] = k
        }
        // Two fish swap places whenever that shortens the trips, so nobody has to rush across the pond.
        func trip(_ i: Int, _ k: Int) -> Float { simd_distance_squared(fish[i].pos, size / 2 + Cinema.pose(s, k, n, 0, size).pos) }
        var better = true, rounds = 0
        while better, rounds < 20 {
            better = false; rounds += 1
            for i in 0..<n where cinema.roles[i] >= stars {
                for j in 0..<i where cinema.roles[j] >= stars {
                    let a = cinema.roles[i], b = cinema.roles[j]
                    if trip(i, b) + trip(j, a) < trip(i, a) + trip(j, b) - 1 { cinema.roles[i] = b; cinema.roles[j] = a; better = true }
                }
            }
        }
    }

    private func light(_ s: Cinema.Scene, _ t: Float, _ dt: Float) {
        let H = size.y
        func on(_ k: Int) -> V2 { cinema.roles.firstIndex(of: k).map { fish[$0].pos } ?? size / 2 }
        var goal: [(V2, Float)] = []
        switch s {
        case .alone: goal = [(on(0), 0.18 * H)]
        case .loveMe: goal = [(on(0), 0.15 * H), (on(1), 0.15 * H)]
        case .petals: goal = [(size / 2, H * (0.34 - 0.17 * max(0, min(1, (t - 4) / 10)) * (1 - max(0, min(1, (t - 15) / 4)))))]
        case .chase: goal = [(on(Cinema.lit(t, fish.count)), 0.15 * H)]
        case .wings: goal = [(on(0), 0.18 * H)] + (fish.count > 8 ? [(on(7), 0.15 * H), (on(8), 0.15 * H)] : [])
        case .three: goal = (0..<min(3, fish.count)).map { (on($0), 0.165 * H) }
        case .mirror: goal = [(on(0), 0.16 * H)] + [-1, 1].map { (size / 2 + V2($0 * 0.35 * H, 0.20 * H * sin(.pi * Cinema.stroke(t) / 8 * $0)), 0.17 * H) }
        case .galaxy: goal = [(size / 2, H * (0.34 + 0.05 * sin(.pi * t / 8)))]
        }
        let quick: Float = s == .chase ? 5 : 3   // the lights sweep, they don't snap
        for i in cinema.lights.indices {
            var l = cinema.lights[i]
            if i < goal.count {
                if l.power < 0.02 { l.pos = goal[i].0; l.radius = goal[i].1 }   // comes on where it is needed, otherwise sweeps across
                l.pos += (goal[i].0 - l.pos) * (1 - exp(-dt * quick))
                l.radius += (goal[i].1 - l.radius) * (1 - exp(-dt * 1.5))
            }
            let want = i < goal.count ? dark * Cinema.flash(s, i, t) : 0
            l.power += (want - l.power) * (1 - exp(-dt * (t > 4 && i < goal.count ? 5 : 1.6)))
            cinema.lights[i] = l
        }
    }
}
