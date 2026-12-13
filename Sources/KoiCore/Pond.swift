import Foundation
import simd

public typealias V2 = SIMD2<Float>

public func wrapAngle(_ a: Float) -> Float { atan2(sin(a), cos(a)) }

struct Random: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

public struct Fish {
    public var pos: V2
    public var heading: Float
    public var speed: Float
    public var length: Float
    public var kind: Int
    public var seed: Float
    public var swim: Float = 0   // tail-wave phase
    public var bend: Float = 0   // how much the body curves while turning
    public internal(set) var roll: Float = 0   // 0 upright, 1 belly up
    public var isCaught: Bool { caught > 0 }
    public internal(set) var hip: Float = 0    // sway of the middle of the body, -1 to 1
    public internal(set) var lift: Float = 0   // jump height; below 0 is a crouch
    public internal(set) var isSolo = false   // dancing a figure, not just standing in the circle
    public internal(set) var stand: Float = 0    // 1 while standing up on its tail fins, dressed
    public internal(set) var arms = V2()         // how far the left and right front fins are raised, as angles
    var velocity = V2()
    var caught: Float = 0   // seconds left of playing dead
    var fear: Float = 0
    var held: Float = 0     // how long the pointer has been on it
    var safe: Float = 0     // can't be caught again straight away
    var wander: Float
    var cruise: Float
    var slot = 0, offset = V2(), offsetSpeed = V2()
}

public struct Ripple {
    public var age: Float = 0
    public var strength: Float
    public var pos: V2?   // the middle of the pond if not set
}

/// All fish movement. Units are screen points; the origin is the top left.
public final class Pond {
    public static let maxRipples = 6, rippleLife: Float = 2.2
    public private(set) var size: V2
    public internal(set) var fish: [Fish] = []
    public private(set) var ripples: [Ripple] = []
    public var dancing = false { didSet { if dancing != oldValue { dancing ? gather() : scatter() } } }
    /// Which dance: the street party, or the slow one in the dark.
    public enum Show { case party, cinema }
    public var show = Show.party { didSet { if dancing, show != oldValue { scatter(); gather() } } }
    /// 0 daylight, 1 dark with spotlights.
    public private(set) var dark: Float = 0
    var cinema = Cinema()
    public var ringRadius: Float { min(size.x, size.y) * 0.30 }

    /// The mouse, or nil when it isn't over the pond. Fish only mind a mouse that is moving.
    public var pointer: V2?
    private var lastPointer: V2?, stillFor: Float = 99
    static let playDead: Float = 5, scareDistance: Float = 170

    // While the song plays, one fish sings at the side.
    public private(set) var singer: Int?
    public private(set) var singing: Float = 0    // 0 swimming, 1 standing and singing
    private let hasSinger: Bool
    /// How much longer a fish is drawn while it stands.
    public static let standingSize: Float = 1.35
    /// Where a fish's tail touches the leaf while it stands.
    public func feet(_ f: Fish) -> V2 { f.pos - V2(cos(f.heading), sin(f.heading)) * f.length * 0.57 * (1 + (Self.standingSize - 1) * f.stand) }
    /// Beside the ring, on the left.
    public var singerSpot: V2 { V2(max(90, size.x / 2 - ringRadius - 175), size.y * 0.55) }
    private var ringCount: Int { max(1, fish.count - (hasSinger ? 1 : 0)) }

    private var rng: Random
    private var ring = V2(), spin = V2(), danceTime: Float = 0, startBeat = Double.nan, split: Float = 0, squeeze: Float = 0
    private var release: Float = 99, time: Float = 0

    public init(size: V2, count: Int, seed: UInt64, hasSinger: Bool = false) {
        self.size = size; self.hasSinger = hasSinger
        rng = Random(s: seed)
        for i in 0..<count {
            fish.append(Fish(pos: V2(.random(in: 0.1...0.9, using: &rng), .random(in: 0.1...0.9, using: &rng)) * size,
                             heading: .random(in: -.pi ... .pi, using: &rng), speed: 45,
                             length: .random(in: 116...146, using: &rng), kind: i % 6,
                             seed: .random(in: 0...100, using: &rng), swim: .random(in: 0...6, using: &rng),
                             wander: .random(in: 0...100, using: &rng), cruise: .random(in: 34...62, using: &rng)))
        }
    }

    public func resize(_ s: V2) {
        guard s.x > 0, s.y > 0, s != size else { return }
        for i in fish.indices { fish[i].pos *= s / size }
        size = s
    }

    public func addRipple(strength: Float, at pos: V2? = nil) {
        if ripples.count >= Self.maxRipples { ripples.removeFirst() }
        ripples.append(Ripple(strength: strength, pos: pos))
    }

    public func step(dt raw: Float, beats: Double) {
        let dt = min(max(raw, 0), 0.05)   // after sleep or a pause, carry on instead of jumping
        time += dt; release += dt
        for i in ripples.indices { ripples[i].age += dt }
        ripples.removeAll { $0.age > Self.rippleLife }
        watchPointer(dt)
        let night = dancing && show == .cinema
        dark = max(0, min(1, dark + (night ? dt / 5 : -dt / 2)))
        if !dancing { wander(dt) } else if night { glide(dt, beats) } else { dance(dt, beats) }
        if !night { for i in cinema.lights.indices { cinema.lights[i].power *= exp(-dt * 3) } }
        dressUp(dt)
    }

    // MARK: Mouse

    /// A click on a fish catches it at once.
    public func click(at p: V2) {
        guard !dancing else { return }
        if let i = fish.indices.first(where: { !fish[$0].isCaught && isOn(fish[$0], p) }) { catchFish(i) }
    }

    func place(_ i: Int, at p: V2, heading: Float) { fish[i].pos = p; fish[i].heading = heading }

    private func isOn(_ f: Fish, _ p: V2) -> Bool {
        let d = p - f.pos, c = cos(f.heading), s = sin(f.heading)
        return abs(d.x * c + d.y * s) < f.length * 0.46 && abs(d.y * c - d.x * s) < f.length * 0.16 + 6
    }

    private func catchFish(_ i: Int) {
        fish[i].caught = Self.playDead; fish[i].held = 0; fish[i].fear = 0
    }

    private func watchPointer(_ dt: Float) {
        if let p = pointer, let l = lastPointer, simd_distance(p, l) > 0.5 { stillFor = 0 } else { stillFor += dt }
        lastPointer = pointer
        for i in fish.indices {
            if fish[i].isCaught {
                fish[i].caught = max(0, fish[i].caught - dt)
                if !fish[i].isCaught { fish[i].fear = 1; fish[i].safe = 1.5 }   // wakes up and darts off
            }
            fish[i].safe = max(0, fish[i].safe - dt)
            fish[i].fear = max(0, fish[i].fear - dt / 1.4)
            fish[i].roll += ((fish[i].isCaught ? 1 : 0) - fish[i].roll) * (1 - exp(-dt * 6))
            guard !dancing, let p = pointer, stillFor < 0.25, !fish[i].isCaught else { fish[i].held = 0; continue }
            let d = simd_distance(p, fish[i].pos)
            if d < Self.scareDistance { fish[i].fear = max(fish[i].fear, min(1, 1.35 - d / Self.scareDistance)) }
            // Keeping the mouse on a fish for a moment catches it; just sweeping past doesn't.
            fish[i].held = isOn(fish[i], p) && fish[i].safe == 0 ? fish[i].held + dt : 0
            if fish[i].held > 0.1 { catchFish(i) }
        }
    }

    // MARK: Free swimming

    private func wander(_ dt: Float) {
        let before = fish
        for i in fish.indices where !(i == singer && singing > 0) {
            var f = fish[i]
            if f.isCaught {   // drift to a stop and bob
                f.speed *= exp(-dt * 8)
                f.pos += V2(cos(f.heading), sin(f.heading)) * f.speed * dt + V2(sin(time * 1.1 + f.seed), cos(time * 0.9 + f.seed)) * 3 * dt
                f.pos += (simd_clamp(f.pos, V2(60, 60), size - 60) - f.pos) * (1 - exp(-dt * 1.5))   // float back into view at the edges
                f.heading = wrapAngle(f.heading + 0.10 * sin(time * 0.7 + f.seed) * dt)
                f.bend *= exp(-dt * 4)
                fish[i] = f
                continue
            }
            f.hip *= exp(-dt * 4); f.lift *= exp(-dt * 4)
            let t = time * 0.35 + f.wander
            var turn = (sin(t) + sin(t * 2.3 + 1)) * 0.35
            // Steer back towards the middle near the edges, and away from close neighbours.
            let m: Float = 110
            var push = V2(max(0, m - f.pos.x) - max(0, f.pos.x - (size.x - m)),
                          max(0, m - f.pos.y) - max(0, f.pos.y - (size.y - m))) / m * 1.6
            for (j, o) in before.enumerated() where j != i {
                let d = f.pos - o.pos, l = simd_length(d)
                if l < 120, l > 0.01 { push += d / l * (1 - l / 120) * 0.9 }
            }
            if release < 2.5 {
                let d = f.pos - size / 2, l = simd_length(d)
                if l > 1 { push += d / l * 0.5 * (1 - release / 2.5) }
            }
            if f.fear > 0, let p = pointer {
                let d = f.pos - p, l = simd_length(d)
                if l > 0.01, l < 320 { push += d / l * f.fear * 2.4 }
            }
            let strength = simd_length(push)
            if strength > 0.01 {
                turn += wrapAngle(atan2(push.y, push.x) - f.heading) * min(2.2 + 7 * f.fear, strength * (1.8 + 4 * f.fear))
            }
            let limit = 2 + 8 * f.fear
            turn = max(-limit, min(limit, turn))
            f.heading = wrapAngle(f.heading + turn * dt)
            let goal = f.cruise * (1 + 0.35 * sin(time * 0.5 + f.seed)) + 400 * f.fear
            f.speed += (goal - f.speed) * (1 - exp(-dt * (1.2 + 9 * f.fear)))
            f.pos += V2(cos(f.heading), sin(f.heading)) * f.speed * dt
            f.pos = simd_clamp(f.pos, V2(-60, -60), size + 60)
            animate(&f, turn, dt)
            fish[i] = f
        }
    }

    func animate(_ f: inout Fish, _ turn: Float, _ dt: Float) {
        f.bend += (max(-1, min(1, turn * 0.35)) - f.bend) * (1 - exp(-dt * 5))
        f.swim += dt * (3.2 + min(f.speed, 420) * 0.035)
    }

    // MARK: Dancing

    private func gather() {
        for i in fish.indices { fish[i].caught = 0; fish[i].fear = 0; fish[i].held = 0 }   // the song wakes everyone
        danceTime = 0; startBeat = .nan; round = nil; split = 0; squeeze = 0
        inFigure = -1; ring = V2(0, 0); spin = V2(0.5, 0.5)
        if show == .cinema {
            cinema.number = -1; cinema.clock = 0; cinema.lastBeats = .nan
            for i in fish.indices { fish[i].velocity = V2(cos(fish[i].heading), sin(fish[i].heading)) * fish[i].speed }
            return
        }
        let c = size / 2
        // Each fish takes the ring place nearest its own direction, so paths rarely cross.
        if hasSinger, singer == nil {
            // An orange one if there is any: black clothes show up best on it.
            let orange = fish.indices.filter { fish[$0].kind == 3 }
            singer = (orange.isEmpty ? Array(fish.indices) : orange).min { simd_distance(fish[$0].pos, singerSpot) < simd_distance(fish[$1].pos, singerSpot) }
        }
        let order = fish.indices.filter { $0 != singer }.sorted { angle(fish[$0].pos - c) < angle(fish[$1].pos - c) }
        let step = 2 * Float.pi / Float(ringCount)
        var lean = V2()
        for (s, i) in order.enumerated() {
            let d = angle(fish[i].pos - c) - Float(s) * step
            lean += V2(cos(d), sin(d))
        }
        ring = V2(repeating: atan2(lean.y, lean.x))
        for (s, i) in order.enumerated() { fish[i].slot = s }
        for i in fish.indices {
            let g = i == singer ? singerSpot : target(fish[i].slot, pulse: 0)
            fish[i].offset = fish[i].pos - g
            fish[i].offsetSpeed = V2(cos(fish[i].heading), sin(fish[i].heading)) * fish[i].speed
            fish[i].isSolo = false
        }
    }

    private func scatter() {
        release = 0; round = nil
        for i in fish.indices { fish[i].isSolo = false }
    }

    private func angle(_ v: V2) -> Float { atan2(v.y, v.x) }

    private func target(_ slot: Int, pulse: Float) -> V2 {
        let inner = slot % 2 == 1
        let a = (inner ? ring.y : ring.x) + Float(slot) * 2 * .pi / Float(ringCount)
        let r = ringRadius * (1 - 0.36 * pulse) * (inner ? 1 - 0.48 * split : 1)
        return size / 2 + V2(cos(a), sin(a)) * r
    }

    // MARK: The party

    public enum Move: CaseIterable { case akabawy, wave, rows, tanoura, windmill, battle, zaffa, duels, flower }
    static let moves = Move.allCases
    /// Each round is 24 beats: a figure for 16, then everyone circles together for 8.
    public private(set) var round: (beat: Float, number: Int)?
    private var inFigure = -1, turned = 0   // how far the circle had turned, in places, when the figure began

    private struct Pose { var pos = V2(), heading: Float = 0, hip: Float = 0, lift: Float = 0, bend: Float = 0, arms = V2() }

    /// Which dancer a fish is in this figure, or nil if it stays in the circle and watches.
    /// In the big figures everyone dances, numbered around the circle so that paths rarely cross.
    private func part(_ move: Move, _ slot: Int, _ t: Float, _ number: Int) -> Int? {
        let n = ringCount, star = (number * 5 + 1) % n
        switch move {
        case .akabawy, .tanoura:
            let cast = move == .akabawy ? 4 : 3, from = (slot - star + n) % n, gap = n / cast
            return gap > 0 && from % gap == 0 && from / gap < cast ? from / gap : nil
        case .battle:   // a new fish every four beats
            return slot == (star + Int(t / 4) * 5) % n ? Int(t / 4) : nil
        default: return (slot + turned + n) % n
        }
    }

    /// What dancer `k` does `t` beats into a figure, as an offset from the middle.
    private func figure(_ move: Move, _ k: Int, _ t: Float) -> Pose {
        let pi = Float.pi, n = Float(ringCount), R = ringRadius, beat = t - t.rounded(.down)
        let place = (Float(k) + 0.5) * 2 * pi / n, alternate: Float = k % 2 == 0 ? 1 : -1
        let hit = 0.5 + 0.5 * cos(beat * 2 * pi)   // 1 on the beat
        func ease(_ x: Float) -> Float { let c = max(0, min(1, x)); return c * c * (3 - 2 * c) }
        func hop(_ x: Float) -> Float { x > 0 && x < 1 ? sin(pi * x) : 0 }
        func at(_ a: Float, _ r: Float) -> V2 { V2(cos(a), sin(a)) * r }
        var p = Pose()
        p.hip = sin(pi * t) * 0.5
        p.arms = V2(repeating: -0.75 * hit)   // claps with its fins
        switch move {
        case .akabawy:
            // Four in a square, all together: one beat bending low, one beat jumping with a half twist.
            let pair = (t / 2).rounded(.down), x = t - pair * 2, side: Float = Int(pair) % 2 == 0 ? 1 : -1
            let low = x < 1 ? sin(pi * x) : 0, air = hop(x - 1), spot = Float(k) * pi / 2 + pi / 4
            p.lift = air - 0.4 * low
            p.bend = side * low * 2.4
            p.hip = sin(4 * pi * t) * 0.5 * low
            p.heading = spot + pi + pi * (pair + ease(x - 1)) + side * 0.4 * low
            p.pos = at(spot + 0.25 * side * cos(pi * ease(x - 1)), 128 + 22 * air)
        case .wave:
            // A jump runs around the circle, then two jumps chase each other.
            let one = pow(max(0, cos(place - pi * t / 2)), 8), two = pow(max(0, cos(2 * place - pi * t / 2)), 4)
            let up = one + (two - one) * ease(t - 7.5)
            p.pos = at(place, R * (0.92 + 0.20 * up)); p.heading = place + pi + 0.16 * sin(pi * t)
            p.lift = 0.85 * up; p.arms = V2(repeating: -1.2 * up)
        case .rows:
            // Two rows step up to each other, stamp, then leap through to the other side and turn round.
            let half = max(1, (ringCount + 1) / 2), bottom = k < half, i = Float(bottom ? k : k - half)
            let phrase = (t / 8).rounded(.down), x = t - phrase * 8, mine: Float = bottom ? 1 : -1
            let side = mine * (Int(phrase) % 2 == 0 ? 1 : -1), steps = (min(x, 3).rounded(.down) + ease(min(x, 3).truncatingRemainder(dividingBy: 1) * 2)) / 3
            let near = 0.62 - 0.28 * min(1, steps), cross = ease((x - 4) / 2)
            p.pos = V2(mine * (1 - 2 * i / max(1, Float(half) - 1)) * R * 0.95 + mine * 0.095 * R, side * R * (near + (-0.62 - near) * cross))
            p.heading = -side * pi / 2 + pi * ease((x - 6) / 1.5) + 0.18 * sin(pi * t) * (x < 4 ? 1 : 0)
            p.lift = x > 3 && x < 4 ? -0.35 * sin(pi * beat) : 0.8 * hop((x - 4) / 2)
        case .tanoura:
            // Three whirl like skirt dancers while they circle each other.
            let a = Float(k) * 2 * pi / 3 + t * pi / 8
            p.heading = a + pi * t
            p.pos = at(a, 118 + 12 * sin(pi * t / 4))
            p.lift = 0.22 + 0.10 * sin(2 * pi * t); p.bend = 1.3; p.arms = V2(repeating: -0.7); p.hip = 0
        case .windmill:
            // Four arms of three sweep round, then back the other way.
            let rows = max(1, ringCount / 4), arm = Float(k / rows), j = Float(k % rows)
            let a = (arm + 0.5) * pi / 2 + 2.4 * sin(pi * t / 16) , back = ease((t - 7.5))
            p.pos = at(a, R * (0.30 + 0.72 * j / max(1, Float(rows) - 1)))
            p.heading = a + pi / 2 + pi * back + 0.12 * sin(pi * t)
            p.lift = 0.6 * hop(t - 7.5) + 0.10 * hit
        case .battle:
            // One after another they jump in and show off; each has another trick.
            let x = t - (t / 4).rounded(.down) * 4
            p.arms = V2(repeating: -1)
            switch k % 3 {
            case 0: p.heading = pi / 2 + 4 * pi * ease((x - 1) / 2.2); p.lift = 0.95 * hop((x - 1) / 2.2)                       // double spin in the air
            case 1: p.heading = pi / 2; p.hip = sin(8 * pi * t) * 0.75; p.lift = -0.25 * hop((x - 1) / 2.5); p.pos.x = 55 * sin(pi * t)   // low shimmy
            default: p.heading = pi / 2 + pi * t; p.pos = at(pi * t - pi / 2, 70); p.bend = 1.6; p.lift = 0.4 * hit                // tight fast circle
            }
        case .zaffa:
            // Wedding procession: a chain that weaves a figure of eight and hops every fourth beat.
            let a = place * n / (n + 1) + pi * t / 8
            func path(_ a: Float) -> V2 { V2(R * 1.02 * cos(a), R * 0.62 * sin(2 * a)) }
            let d = path(a + 0.02) - path(a)
            p.pos = path(a); p.heading = atan2(d.y, d.x) + 0.15 * sin(pi * t + place)
            p.lift = 0.5 * hop(t.truncatingRemainder(dividingBy: 4) - 3); p.hip = sin(pi * t) * 0.75
        case .duels:
            // Pairs circle nose to nose and take turns lunging, like stick fighters.
            let pairs = max(1, ringCount / 2), pair = Float(min(k / 2, pairs - 1)), second = k % 2 == 1
            let a = (pair + 0.5) * 2 * pi / Float(pairs), b = a + pi / 2 * (second ? -1 : 1) * -1 + t * 0.42
            let lunge = (Int(t) % 2 == 0) != second ? sin(pi * beat) : 0
            p.pos = at(a, R * 0.84) + at(b, 76 - 22 * lunge)
            p.heading = b + pi + 0.25 * sin(pi * t)
            p.lift = 0.45 * lunge; p.hip = sin(2 * pi * t) * 0.4
        case .flower:
            // Opens and closes: every other fish goes in while its neighbours go out and twirl.
            let w = alternate * cos(pi * t / 4), out = (t / 8 + (alternate > 0 ? 0 : 0.5)), turn = out.rounded(.down) + ease((out - out.rounded(.down) - 0.36) / 0.28 * 1)
            p.pos = at(place + 0.12 * sin(pi * t / 8), R * (0.76 - 0.30 * w))
            p.heading = place + pi + 2 * pi * turn
            p.lift = 0.15 * hit + 0.3 * max(0, -w)
        }
        return p
    }

    private func sing(_ i: Int, _ beats: Double, _ dt: Float) {
        var f = fish[i]
        let w: Float = 2.8
        f.offsetSpeed += (-2 * w * f.offsetSpeed - w * w * f.offset) * dt
        f.offset += f.offsetSpeed * dt
        let next = singerSpot + f.offset, v = dt > 0 ? (next - f.pos) / dt : V2()
        f.pos = next; f.velocity = v
        f.speed += (simd_length(v) - f.speed) * (1 - exp(-dt * 10))
        let t = Float(beats.truncatingRemainder(dividingBy: 8)), beat = t - t.rounded(.down), hit = 0.5 + 0.5 * cos(beat * 2 * .pi)
        let up = -Float.pi / 2   // head up
        let want = simd_length(v) > 60 ? angle(v) : up + 0.10 * sin(.pi * t) * singing
        let turn = max(-7, min(7, wrapAngle(want - f.heading) * 9))
        f.heading = wrapAngle(f.heading + turn * dt)
        animate(&f, turn * 0.3, dt)
        // Sways, bounces, holds the microphone stand with one fin and works the crowd with the other.
        let k = 1 - exp(-dt * 16)
        f.hip += (0.42 * sin(.pi * t) * singing - f.hip) * k
        f.lift += (0.07 * hit * singing - f.lift) * k
        f.arms += (V2(-1.35 - 0.45 * hit - 0.2 * sin(.pi * t / 2), -0.62) * singing - f.arms) * k
        fish[i] = f
    }

    /// Stands the singer up, and lets it back into the water afterwards.
    private func dressUp(_ dt: Float) {
        if !dancing { for i in fish.indices { fish[i].arms *= exp(-dt * 6) } }
        guard let i = singer else { return }
        let party = dancing && show == .party, up = party && (singing > 0 || simd_length(fish[i].offset) < 25)
        singing = max(0, min(1, singing + (up ? dt : -dt) / 0.6))
        fish[i].stand = singing * singing * (3 - 2 * singing)
        if !party, singing == 0 { if !dancing { fish[i].fear = 0.3; fish[i].offset = V2() }; singer = nil }
    }

    private func dance(_ dt: Float, _ beats: Double) {
        danceTime += dt
        let ready = danceTime > 3
        if ready, startBeat.isNaN { startBeat = beats.rounded(.down) }
        let b = ready ? max(0, beats - startBeat) : 0
        let number = Int(b / 24), inRound = Float(b - Double(number) * 24)
        if ready { round = (inRound, number) }
        let dancingFigure = ready && inRound < 16 && ringCount >= 4
        let move = Self.moves[number % Self.moves.count]
        let step = 2 * Float.pi / Float(ringCount)
        if dancingFigure, inFigure != number { inFigure = number; turned = Int((wrapAngle(ring.x) / step - 0.5).rounded()) }
        let beat = Float(beats - beats.rounded(.down))
        let hit = ready ? 0.5 + 0.5 * cos(beat * 2 * .pi) : 0   // 1 on the beat, 0 between beats
        let wide = 0.5 - 0.5 * cos(inRound / 2 * 2 * .pi)

        // The circle: turns gently around a figure, then really moves when everyone joins in.
        var goal = V2(0.75, 0.75), twoRings = false
        if dancingFigure { goal = V2(repeating: number % 2 == 0 ? 0.10 : -0.10) } else if ready {
            switch number % 4 {
            case 0: goal = V2(0.9, 0.9)
            case 1: goal = V2(0.7, -0.9); twoRings = true
            case 2: goal = V2(-0.9, -0.9)
            default: goal = V2(0.5, 0.5)
            }
            goal *= 0.75 + 0.5 * hit
        }
        spin += (goal - spin) * (1 - exp(-dt * 3))
        ring += spin * dt
        if !twoRings {
            // After the two-ring move, slide the inner fish back to evenly spaced places.
            let gap = 4 * Float.pi / Float(ringCount), d = ring.y - ring.x
            ring.y -= (d - (d / gap).rounded() * gap) * (1 - exp(-dt * 2))
        }
        split += ((twoRings ? 1 : 0) - split) * (1 - exp(-dt * 2))
        let pulse = dancingFigure ? 0.16 * hit : (ready && number % 4 == 3 ? wide : 0.12 * hit)
        squeeze += (pulse - squeeze) * (1 - exp(-dt * 10))

        let w: Float = ready ? 3.6 : 2.3
        if let i = singer { sing(i, beats, dt) }
        for i in fish.indices where i != singer {
            var f = fish[i]
            let role = dancingFigure ? part(move, f.slot, inRound, number) : nil, nowSolo = role != nil
            let pose = role.map { figure(move, $0, inRound) } ?? Pose()
            let place = nowSolo ? size / 2 + pose.pos : target(f.slot, pulse: squeeze)
            if nowSolo != f.isSolo {   // walk in or out of the middle smoothly
                f.isSolo = nowSolo
                f.offset = f.pos - place; f.offsetSpeed = f.velocity
            }
            // The distance to the fish's place shrinks smoothly to zero, without overshoot.
            f.offsetSpeed += (-2 * w * f.offsetSpeed - w * w * f.offset) * dt
            f.offset += f.offsetSpeed * dt
            let next = place + f.offset
            let v = dt > 0 ? (next - f.pos) / dt : V2()
            f.pos = next; f.velocity = v
            f.speed += (simd_length(v) - f.speed) * (1 - exp(-dt * 10))

            let far = min(1, simd_length(f.offset) / 120), out = f.pos - size / 2
            var want = f.heading, gain: Float = 7, limit: Float = 6
            if nowSolo, far < 0.5 {
                want = pose.heading; gain = 16; limit = 14
            } else {
                // Watch the middle, or face along the ring; while still far away, face the way it's swimming.
                let s = f.slot % 2 == 1 ? spin.y : spin.x
                var look = V2(-out.y, out.x) / max(1, simd_length(out)) * (s >= 0 ? 1 : -1)
                if dancingFigure { look = -out / max(1, simd_length(out)) }
                let face = look * (1 - far) + v / max(60, simd_length(v)) * far
                if simd_length(face) > 0.05 { want = angle(face) }
            }
            let turn = max(-limit, min(limit, wrapAngle(want - f.heading) * gain))
            f.heading = wrapAngle(f.heading + turn * dt)
            animate(&f, nowSolo ? 0 : turn * 0.6, dt)

            let show = nowSolo ? 1 - far : 0, follow = 1 - exp(-dt * 22)
            // The crowd sways along a little, neighbours in opposite directions.
            let sway = dancingFigure && !nowSolo ? 0.22 * sin(Float(beats - (beats / 2).rounded(.down) * 2) * .pi) * (f.slot % 2 == 0 ? 1 : -1) : 0
            f.hip += (pose.hip * show + sway - f.hip) * follow
            f.lift += (pose.lift * show - f.lift) * follow
            f.arms += (pose.arms * show - f.arms) * follow
            if nowSolo { f.bend += (pose.bend * show - f.bend) * follow }
            fish[i] = f
        }
    }
}
