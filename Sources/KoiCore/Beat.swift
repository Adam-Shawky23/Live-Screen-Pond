import Foundation

/// Finds bass hits in sound samples. Returns each hit's time in seconds since the first sample, and its strength.
public final class BeatDetector {
    private let rate: Double, hop: Int, a: Float
    private var lp1: Float = 0, lp2: Float = 0, sum: Float = 0, n = 0, frames = 0
    private var previous: Float = 0, lastHit = -1.0
    private var history = [Float](repeating: 0, count: 86), at = 0

    public init(sampleRate: Double) {
        rate = sampleRate
        hop = max(1, Int(sampleRate / 86))
        a = Float(1 - exp(-2 * Double.pi * 130 / sampleRate))
    }

    public func process(_ samples: [Float]) -> [(time: Double, strength: Float)] {
        var hits: [(Double, Float)] = []
        for x in samples {
            lp1 += a * (x - lp1); lp2 += a * (lp1 - lp2)
            sum += lp2 * lp2; n += 1
            guard n == hop else { continue }
            let level = sqrt(sum / Float(hop)); sum = 0; n = 0; frames += 1
            let rise = max(0, level - previous); previous = level
            let mean = history.reduce(0, +) / Float(history.count)
            let t = Double(frames * hop) / rate
            if rise > 0.004, rise > mean * 4, t - lastHit > 0.28 {
                hits.append((t, min(1, rise / (mean * 16 + 0.02))))
                lastHit = t
            }
            history[at] = rise; at = (at + 1) % history.count
        }
        return hits
    }
}

/// A steady count of beats that never runs backwards. Follows real hits when there are any.
public final class BeatClock {
    public static let fallbackBPM = 108.0
    public private(set) var bpm: Double
    private let expected: Double?
    private var phase = 0.0, now = 0.0, pending = 0.0
    private var recent: [(time: Double, strength: Double)] = []

    /// When the song's tempo is known, the clock only has to find where the beats fall, so it locks on within seconds.
    public init(expected: Double? = nil) { self.expected = expected; bpm = expected ?? Self.fallbackBPM }

    public func beats(at t: Double) -> Double { phase + (t - now) * bpm / 60 }

    /// Tries every tempo and keeps the one where the last 12 seconds of hits line up best.
    /// Off-beat drums cancel out, so busy rhythms don't confuse it.
    public func hit(at t: Double, strength: Float = 1) {
        let weight = Double(max(0.2, strength))
        recent.append((t, weight * weight))   // strong drums count much more
        recent.removeAll { t - $0.time > 12 }
        guard recent.count >= (expected == nil ? 6 : 3), t - recent[0].time > (expected == nil ? 6 : 1.5) else { return }
        var best = (score: 0.0, bpm: bpm, x: 0.0, y: 0.0)
        let middle = expected ?? Self.fallbackBPM, tempos = expected.map { stride(from: $0 - 3, through: $0 + 3, by: 0.25) } ?? stride(from: 80.0, through: 150.0, by: 0.5)
        for tempo in tempos {
            var x = 0.0, y = 0.0
            for h in recent {
                let a = 2 * Double.pi * (h.time - t) * tempo / 60
                x += h.strength * cos(a); y += h.strength * sin(a)
            }
            let off = log2(tempo / middle)
            // Slightly prefer dance tempos, and staying where we are.
            let score = (x * x + y * y).squareRoot() * exp(-off * off * 1.5) * (abs(tempo - bpm) < 3 ? 1.1 : 1)
            if score > best.score { best = (score, tempo, x, y) }
        }
        let onBeat = beats(at: t)
        bpm += (best.bpm - bpm) * 0.35
        // Keep the count unbroken at this moment, then ease towards the pulse.
        phase = onBeat - (t - now) * bpm / 60
        let goal = -atan2(best.y, best.x) / (2 * .pi)
        let error = goal - onBeat
        pending = (error - error.rounded()) * 0.4
    }

    @discardableResult public func advance(to t: Double) -> Double {
        let dt = max(0, t - now)
        let fix = pending * min(1, dt * 8)
        pending -= fix
        phase += max(0, dt * bpm / 60 + fix)
        now = max(now, t)
        return phase
    }
}

/// How loud the voice range is right now, 0 to 1, for moving the singer's mouth.
/// It can't separate voice from instruments, but quick changes in this range mostly follow the words.
public final class VoiceMeter {
    private let low: Float, high: Float, block: Int
    private var a: Float = 0, b: Float = 0, sum: Float = 0, n = 0, peak: Float = 0.02, floor: Float = 0
    public private(set) var level: Float = 0

    public init(sampleRate: Double) {
        low = Float(1 - exp(-2 * Double.pi * 350 / sampleRate)); high = Float(1 - exp(-2 * Double.pi * 2800 / sampleRate))
        block = max(1, Int(sampleRate / 50))
    }
    public func process(_ samples: [Float]) {
        for x in samples {
            a += low * (x - a); b += high * (x - a - b)
            sum += b * b; n += 1
            guard n == block else { continue }
            let rms = sqrt(sum / Float(block)); sum = 0; n = 0
            peak = max(rms, peak * 0.996, 0.004)
            floor += (rms - floor) * (rms < floor ? 0.2 : 0.01)
            let open = max(0, min(1, (rms - floor * 1.1) / max(0.002, (peak - floor) * 0.8)))
            level += (open - level) * (open > level ? 0.7 : 0.4)
        }
    }
}
