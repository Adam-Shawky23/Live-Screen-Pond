import XCTest
import simd
@testable import KoiCore

final class ArtistMatcherTests: XCTestCase {
    func testMatches() {
        for s in ["Hamo ElMorshdy", "Hamo El Morshedy", "hamo elmorshedy", "Hamo Al Morshidi", "Essam Sasa, Hamo El-Morshedy", "حمو المرشدي", "حمو المرشدى", "حَمّو المُرشدي", "عصام صاصا و حمو المرشدي"] {
            XCTAssertTrue(ArtistMatcher.isHamo(title: "x", artist: s), s)
        }
        XCTAssertTrue(ArtistMatcher.isHamo(title: "مهرجان (مع حمو المرشدي)", artist: "x"))
    }
    func testRejects() {
        for s in ["", "Mohamed Hamaki", "Hamo Bika", "حمو بيكا", "المرشدي", "MoreSidemen"] {
            XCTAssertFalse(ArtistMatcher.isHamo(title: "x", artist: s), s)
        }
    }
}

final class DanceSongTests: XCTestCase {
    func testOnlyThisSong() {
        let t = "انا 5 استار على كوكبى"
        XCTAssertTrue(ArtistMatcher.isDanceSong(title: t, artist: "Hamo ElMorshdy"))
        XCTAssertTrue(ArtistMatcher.isDanceSong(title: "أنا ٥ استار علي كوكبي (Official)", artist: "حمو المرشدي"))
        XCTAssertFalse(ArtistMatcher.isDanceSong(title: "Hamo Ababa La2 Hamo Ababa No", artist: "Hamo ElMorshdy"))
        XCTAssertFalse(ArtistMatcher.isDanceSong(title: "أنا مبقعش", artist: "Hamo ElMorshdy"))
        XCTAssertFalse(ArtistMatcher.isDanceSong(title: "Disparate Youth (Radio Edit)", artist: "Santigold"))
        XCTAssertFalse(ArtistMatcher.isDanceSong(title: t, artist: "Someone Else"))
    }
}

final class CinemaTests: XCTestCase {
    let size = V2(1710, 1107)
    func pond(_ seed: UInt64 = 3) -> Pond { Pond(size: size, count: 13, seed: seed, hasSinger: true) }
    func run(_ p: Pond, _ t: inout Double, _ s: Double, each: (() -> Void)? = nil) {
        for _ in 0..<Int(s * 60) { t += 1/60.0; p.step(dt: 1/60, beats: t * 1.75); each?() }
    }
    func testEachSongGetsItsOwnShow() {
        XCTAssertEqual(ArtistMatcher.show(title: "Love Me Not", artist: "Ravyn Lenae"), .cinema)
        XCTAssertEqual(ArtistMatcher.show(title: "Love Me Not (feat. Rex Orange County)", artist: "Ravyn Lenae & Rex Orange County"), .cinema)
        XCTAssertEqual(ArtistMatcher.show(title: "انا 5 استار على كوكبى", artist: "Hamo ElMorshdy"), .party)
        XCTAssertNil(ArtistMatcher.show(title: "Love Me Not", artist: "Someone Else"))
        XCTAssertNil(ArtistMatcher.show(title: "Skin Tight", artist: "Ravyn Lenae"))
        XCTAssertNil(ArtistMatcher.show(title: "", artist: ""))
    }
    func testSlowSmoothAndOnScreen() {
        for seed in 1...4 as ClosedRange<UInt64> {
            let p = pond(seed); var t = 0.0; run(p, &t, 8); p.show = .cinema; p.dancing = true
            var last = p.fish.map(\.pos), speed = last.map { _ in V2() }, fastest: Float = 0, jerk: Float = 0, frames = 0
            run(p, &t, 190) {
                frames += 1
                for (i, f) in p.fish.enumerated() {
                    let v = (f.pos - last[i]) * 60
                    fastest = max(fastest, simd_length(v)); if frames > 2 { jerk = max(jerk, simd_distance(v, speed[i])) }
                    last[i] = f.pos; speed[i] = v
                    XCTAssertTrue(f.pos.x > 0 && f.pos.x < 1710 && f.pos.y > 0 && f.pos.y < 1107)
                }
                XCTAssertNil(p.singer)
            }
            XCTAssertLessThan(fastest, 330); XCTAssertLessThan(jerk, 16)
        }
    }
    func testGoesDarkWithLightsOnTheStarsAndBrightAgain() {
        let p = pond(); var t = 0.0; run(p, &t, 3); XCTAssertEqual(p.dark, 0)
        p.show = .cinema; p.dancing = true
        var seen = Set<Int>(), stars = Set<Int>()
        run(p, &t, 190) {
            let beat = p.cinema.clock.truncatingRemainder(dividingBy: Cinema.length), s = Cinema.scene(p.cinema.number)
            guard beat > 8, beat < 19, p.cinema.number < 8 else { return }
            if s == .chase, beat.truncatingRemainder(dividingBy: 1) < 0.6 { return }   // the light is on its way
            XCTAssertEqual(p.dark, 1); seen.insert(p.cinema.number)
            for i in p.fish.indices where p.fish[i].isSolo {
                stars.insert(i)
                XCTAssertTrue(p.spotlights.contains { simd_distance($0.pos, p.fish[i].pos) < $0.radius * 0.75 }, "\(s)")
            }
        }
        XCTAssertEqual(seen.count, 8); XCTAssertGreaterThan(stars.count, 8)
        p.dancing = false; run(p, &t, 3)
        XCTAssertEqual(p.dark, 0); XCTAssertTrue(p.spotlights.isEmpty)
    }
    func testChangingFromOneSongToTheOther() {
        let p = pond(5); var t = 0.0; run(p, &t, 4); p.dancing = true; run(p, &t, 12); XCTAssertNotNil(p.singer)
        var last = p.fish.map(\.pos), worst: Float = 0
        let check = { for (i, f) in p.fish.enumerated() { worst = max(worst, simd_distance(f.pos, last[i])); last[i] = f.pos } }
        p.show = .cinema; run(p, &t, 10, each: check)
        XCTAssertNil(p.singer); XCTAssertEqual(p.dark, 1); XCTAssertTrue(p.fish.allSatisfy { $0.stand == 0 })
        p.show = .party; run(p, &t, 8, each: check)
        XCTAssertNotNil(p.singer); XCTAssertEqual(p.dark, 0); XCTAssertLessThan(worst, 22)
    }
    func testSmallPondsAreSafe() {
        for n in 1...4 { let p = Pond(size: V2(800, 600), count: n, seed: 1); var t = 0.0; p.show = .cinema; p.dancing = true; run(p, &t, 115); XCTAssertTrue(p.fish.allSatisfy { $0.pos.x.isFinite }) }
    }
    func testOpensQuietlyThenBuilds() {
        let p = pond(4); var t = 0.0; run(p, &t, 6); p.show = .cinema; p.dancing = true
        var rise: [Float] = [], fins: [Float] = []
        for _ in 0..<10 {
            var a: Float = 0, b: Float = 0
            run(p, &t, 18) { a = max(a, p.fish.map(\.lift).max()!); b = max(b, -p.fish.map(\.arms.x).min()!) }
            rise.append(a); fins.append(b)
        }
        XCTAssertLessThan(rise[0], rise[4] * 0.6); XCTAssertLessThan(fins[0], fins[5] * 0.7)
        XCTAssertLessThan(rise.max()!, 0.36)   // rises, no jumps
    }
    /// Fins open widest, and the group moves fastest, on every second beat of the music, once the opening is over.
    func testMovesLandOnTheBeat() {
        let p = pond(6); var t = 0.0; run(p, &t, 3); p.show = .cinema; p.dancing = true; run(p, &t, 70)
        var fins = [Float](repeating: 0, count: 10), speed = fins, seen = fins, last = p.fish.map(\.pos), now = t
        run(p, &t, 130) {
            now += 1/60.0
            let b = now * 1.75 / 2, i = min(9, Int((b - b.rounded(.down)) * 10))
            fins[i] -= p.fish.map(\.arms.x).reduce(0, +) / 13; seen[i] += 1
            for (j, f) in p.fish.enumerated() { speed[i] += simd_distance(f.pos, last[j]) / 13; last[j] = f.pos }
        }
        let f = fins.indices.map { fins[$0] / seen[$0] }, v = speed.indices.map { speed[$0] / seen[$0] }
        XCTAssertLessThanOrEqual(f.firstIndex(of: f.max()!)!, 1); XCTAssertGreaterThan(f.max()!, f.min()! * 2)
        XCTAssertLessThanOrEqual(v.firstIndex(of: v.max()!)!, 3); XCTAssertGreaterThan(v.max()!, v.min()! * 1.5)
    }
}

final class PondTests: XCTestCase {
    let size = SIMD2<Float>(1440, 932)
    func run(_ p: Pond, _ seconds: Float, beats: Double = 0, bpm: Double = 110, each: (() -> Void)? = nil) {
        var b = beats
        for _ in 0..<Int(seconds * 60) { b += bpm / 60 / 60; p.step(dt: 1/60, beats: b); each?() }
    }
    func testFreeSwimStaysOnScreenAndSmooth() {
        let p = Pond(size: size, count: 12, seed: 1)
        var last = p.fish.map(\.pos)
        run(p, 120) {
            for (i, f) in p.fish.enumerated() {
                XCTAssertTrue(f.pos.x > -80 && f.pos.x < 1520 && f.pos.y > -80 && f.pos.y < 1012)
                XCTAssertLessThan(simd_distance(f.pos, last[i]), 6)
            }
            last = p.fish.map(\.pos)
        }
    }
    func testGathersInRingWithin3Seconds() {
        for seed in 1...10 as ClosedRange<UInt64> {
            let p = Pond(size: size, count: 12, seed: seed)
            run(p, 20); p.dancing = true; run(p, 3)
            for f in p.fish { XCTAssertEqual(simd_distance(f.pos, size / 2), p.ringRadius, accuracy: 45) }
        }
    }
    func testNoJumpsThroughWholeDanceAndRelease() {
        let p = Pond(size: size, count: 12, seed: 3)
        run(p, 5)
        var last = p.fish.map(\.pos), lastH = p.fish.map(\.heading), worst: Float = 0, turn: Float = 0
        let check = {
            for (i, f) in p.fish.enumerated() {
                worst = max(worst, simd_distance(f.pos, last[i]))
                turn = max(turn, abs(wrapAngle(f.heading - lastH[i])))
            }
            last = p.fish.map(\.pos); lastH = p.fish.map(\.heading)
        }
        p.dancing = true; run(p, 130, each: check)
        p.dancing = false; run(p, 10, beats: 238, each: check)
        XCTAssertLessThan(worst, 22)
        XCTAssertLessThan(turn, 0.25)
    }
    /// Runs the party and calls `each` with the beat within the 24-beat round, and the round number.
    func party(_ p: Pond, rounds: Int, each: (Float, Int) -> Void) {
        p.dancing = true
        for i in 0..<Int(60 * (3.1 + Float(rounds) * 24 * 60 / 110)) {
            p.step(dt: 1/60, beats: Double(i) / 60 * 110 / 60)
            if let r = p.round { each(r.beat, r.number) }
        }
    }
    func testEveryFigureHasItsCastAndStaysClearOfSingerAndEachOther() {
        let p = Pond(size: V2(1710, 1107), count: 13, seed: 8, hasSinger: true); run(p, 5)
        let cast: [Pond.Move: Int] = [.akabawy: 4, .tanoura: 3, .battle: 1]
        var seen = Set<Int>(), closest: [Pond.Move: Float] = [:], left: [Pond.Move: Float] = [:]
        party(p, rounds: Pond.moves.count) { beat, n in
            guard beat > 4, beat < 15.9 else { return }
            let move = Pond.moves[n % Pond.moves.count], on = p.fish.indices.filter { p.fish[$0].isSolo }
            XCTAssertEqual(on.count, cast[move] ?? 12, "\(move)"); seen.insert(n)
            for i in p.fish.indices where i != p.singer {
                left[move] = min(left[move] ?? 999, p.fish[i].pos.x - p.singerSpot.x)
                for j in p.fish.indices where j > i && j != p.singer { closest[move] = min(closest[move] ?? 999, simd_distance(p.fish[i].pos, p.fish[j].pos)) }
            }
        }
        XCTAssertEqual(seen.count, 9)
        for m in Pond.moves { XCTAssertGreaterThan(closest[m]!, 55, "\(m)"); XCTAssertGreaterThan(left[m]!, 110, "\(m)") }
    }
    func testFiguresMoveTheBody() {
        let p = Pond(size: size, count: 12, seed: 9)
        var jump: [Int: Float] = [:], spun: Float = 0, last: Float?
        party(p, rounds: 4) { beat, n in
            guard beat > 5, beat < 15 else { last = nil; return }
            jump[n] = max(jump[n] ?? 0, p.fish.map(\.lift).max()!)
            if n == 3, let f = p.fish.first(where: \.isSolo) { if let l = last { spun += abs(wrapAngle(f.heading - l)) }; last = f.heading }
        }
        for n in 0..<3 { XCTAssertGreaterThan(jump[n]!, 0.6, "\(n)") }
        XCTAssertGreaterThan(spun, 4 * 2 * .pi)
    }
    func testBodiesRelaxAfterSong() {
        let p = Pond(size: size, count: 12, seed: 10); party(p, rounds: 1) { _, _ in }
        p.dancing = false; run(p, 3)
        for f in p.fish { XCTAssertLessThan(abs(f.hip), 0.02); XCTAssertLessThan(abs(f.lift), 0.02); XCTAssertFalse(f.isSolo) }
    }
    func testDriftsApartAfterSong() {
        let p = Pond(size: size, count: 12, seed: 4)
        p.dancing = true; run(p, 10); p.dancing = false; run(p, 3)
        let r = p.fish.map { simd_distance($0.pos, size / 2) }
        XCTAssertGreaterThan(r.max()! - r.min()!, 60)
    }
    func testLongPauseAndResizeAreSafe() {
        let p = Pond(size: size, count: 12, seed: 5)
        p.step(dt: 3600, beats: 0)
        p.resize(SIMD2(800, 600)); run(p, 10)
        for f in p.fish { XCTAssertTrue(f.pos.x.isFinite && f.pos.x < 880 && f.pos.y < 680) }
    }
    func testRipplesAreLimitedAndExpire() {
        let p = Pond(size: size, count: 12, seed: 6)
        for _ in 0..<50 { p.addRipple(strength: 1) }
        XCTAssertLessThanOrEqual(p.ripples.count, Pond.maxRipples)
        run(p, 5); XCTAssertTrue(p.ripples.isEmpty)
    }
}

final class StageTests: XCTestCase {
    let size = SIMD2<Float>(1710, 1107)
    func run(_ p: Pond, _ from: inout Double, _ seconds: Double, each: (() -> Void)? = nil) {
        for _ in 0..<Int(seconds * 60) { from += 1/60.0; p.step(dt: 1/60, beats: from * 1.75); each?() }
    }
    func testSingerStandsAtTheSideAndReturns() {
        for seed in 1...8 as ClosedRange<UInt64> {
            let p = Pond(size: size, count: 13, seed: seed, hasSinger: true); var t = 0.0
            run(p, &t, 10); XCTAssertNil(p.singer)
            p.dancing = true; run(p, &t, 5)
            XCTAssertEqual(p.singing, 1)
            let f = p.fish[p.singer!]
            XCTAssertEqual(f.stand, 1); XCTAssertEqual(f.kind, 3); XCTAssertLessThan(simd_distance(f.pos, p.singerSpot), 5)
            XCTAssertLessThan(abs(wrapAngle(f.heading + .pi / 2)), 0.25)   // upright
            XCTAssertGreaterThan(size.x / 2 - f.pos.x, p.ringRadius + 100)     // clear of the dancers
            let ring = p.fish.indices.filter { $0 != p.singer && !p.fish[$0].isSolo }
            for i in ring { XCTAssertGreaterThan(simd_distance(p.fish[i].pos, size / 2), p.ringRadius * 0.75) }
            p.dancing = false; run(p, &t, 4)
            XCTAssertNil(p.singer); XCTAssertTrue(p.fish.allSatisfy { $0.stand == 0 && abs($0.arms.x) < 0.01 })
        }
    }
    func testQuickStopsAndStartsAreSafe() {
        let p = Pond(size: size, count: 13, seed: 5, hasSinger: true); var t = 0.0
        for i in 0..<40 { p.dancing.toggle(); run(p, &t, 0.3 + Double(i % 7) * 0.9) }
        p.dancing = false; run(p, &t, 5)
        XCTAssertTrue(p.fish.allSatisfy { $0.stand == 0 && $0.pos.x.isFinite })
    }
    func testMouthOpensWithVoiceAndClosesInSilence() {
        let v = VoiceMeter(sampleRate: 48000)
        let tone = (0..<9600).map { Float(sin(Double($0) / 48000 * 2 * .pi * 900) * 0.3) }
        v.process([Float](repeating: 0, count: 9600)); v.process(tone); XCTAssertGreaterThan(v.level, 0.6)
        v.process([Float](repeating: 0, count: 14400)); XCTAssertLessThan(v.level, 0.05)
    }
}

final class MouseTests: XCTestCase {
    let size = SIMD2<Float>(1440, 932)
    /// One fish in the middle, so nothing else affects it.
    func one() -> Pond { let p = Pond(size: size, count: 1, seed: 1); p.place(0, at: size / 2, heading: 0); return p }
    func run(_ p: Pond, _ s: Float, _ mouse: (Float) -> V2?) {
        for i in 0..<Int(s * 60) { p.pointer = mouse(Float(i) / 60); p.step(dt: 1/60, beats: 0) }
    }
    /// Keep the pointer on the fish, jiggling, until it is caught.
    func grab(_ p: Pond) {
        for i in 0..<30 where !p.fish[0].isCaught { p.pointer = p.fish[0].pos + V2(Float(i % 2), 0); p.step(dt: 1/60, beats: 0) }
        p.pointer = nil
    }
    func testFleesFromMovingMouse() {
        let p = one(), m = size / 2 + V2(100, 0)
        run(p, 1) { m + V2(sin($0 * 20) * 5, 0) }
        XCTAssertGreaterThan(simd_distance(p.fish[0].pos, m), 220)
        XCTAssertFalse(p.fish[0].isCaught)
    }
    func testIgnoresStillOrDistantMouse() {
        let p = one(), m = size / 2 + V2(60, 0)
        p.pointer = m; p.step(dt: 1/60, beats: 0)
        run(p, 2) { _ in m }
        XCTAssertLessThan(p.fish[0].speed, 90); XCTAssertFalse(p.fish[0].isCaught)
        let q = one(); run(q, 1) { V2(100 + $0 * 50, 100) }
        XCTAssertLessThan(q.fish[0].speed, 90)
    }
    func testCaughtFishPlaysDeadFor5SecondsThenReturns() {
        let p = one(); grab(p)
        XCTAssertTrue(p.fish[0].isCaught)
        let at = p.fish[0].pos
        run(p, 4.8) { _ in nil }
        XCTAssertTrue(p.fish[0].isCaught); XCTAssertGreaterThan(p.fish[0].roll, 0.95)
        XCTAssertLessThan(simd_distance(p.fish[0].pos, at), 60)
        run(p, 0.4) { _ in nil }
        XCTAssertFalse(p.fish[0].isCaught)
        run(p, 2) { _ in nil }
        XCTAssertLessThan(p.fish[0].roll, 0.05); XCTAssertGreaterThan(simd_distance(p.fish[0].pos, at), 80)
    }
    func testQuickSwipeDoesNotCatch() {
        let p = one(); run(p, 0.5) { V2(300 + $0 * 4000, 466) }
        XCTAssertFalse(p.fish[0].isCaught)
    }
    func testClickCatches() {
        let p = one(); p.click(at: p.fish[0].pos + V2(10, 5)); XCTAssertTrue(p.fish[0].isCaught)
        let q = one(); q.click(at: V2(50, 50)); XCTAssertFalse(q.fish[0].isCaught)
    }
    func testSongWakesCaughtFishAndDancersIgnoreMouse() {
        let p = one(); grab(p); p.dancing = true
        XCTAssertFalse(p.fish[0].isCaught)
        for i in 0..<240 { p.pointer = p.fish[0].pos + V2(Float(i % 2), 0); p.step(dt: 1/60, beats: Double(i) / 33) }
        XCTAssertFalse(p.fish[0].isCaught)
        XCTAssertEqual(simd_distance(p.fish[0].pos, size / 2), p.ringRadius, accuracy: 60)
    }
    func testChasedFishStayOnScreen() {
        let p = Pond(size: size, count: 12, seed: 2)
        for i in 0..<3600 {
            p.pointer = p.fish[(i / 120) % 12].pos + V2(Float(i % 3) - 30, 20); p.step(dt: 1/60, beats: 0)
            for f in p.fish { XCTAssertTrue(f.pos.x >= -60 && f.pos.x <= 1500 && f.pos.y >= -60 && f.pos.y <= 992) }
        }
    }
}

final class BeatTests: XCTestCase {
    func kicks(bpm: Double, seconds: Double, rate: Double = 48000) -> [Float] {
        let gap = 60 / bpm
        return (0..<Int(seconds * rate)).map { n in
            let t = Double(n) / rate, x = t.truncatingRemainder(dividingBy: gap)
            return Float(0.7 * exp(-x * 25) * sin(2 * .pi * 60 * x) + 0.08 * sin(2 * .pi * 900 * t))
        }
    }
    func testFindsKicks() {
        let d = BeatDetector(sampleRate: 48000)
        let hits = d.process(kicks(bpm: 120, seconds: 10))
        XCTAssertTrue((17...21).contains(hits.count), "\(hits.count)")
    }
    func testSilenceHasNoBeats() {
        XCTAssertTrue(BeatDetector(sampleRate: 48000).process([Float](repeating: 0, count: 480_000)).isEmpty)
    }
    func testClockLocksToTempoAndPhase() {
        let c = BeatClock(); var t = 0.0, last = 0.0, next = 0.5
        while t < 20 {
            t += 1/60.0
            if t >= next { c.hit(at: next); next += 0.5 }
            let b = c.advance(to: t); XCTAssertGreaterThanOrEqual(b, last); last = b
        }
        XCTAssertEqual(c.bpm, 120, accuracy: 3)
        let frac = c.beats(at: next - 0.5); XCTAssertEqual(frac, frac.rounded(), accuracy: 0.12)
    }
    /// Drum hits (seconds, strength) heard from the real song. Its big drum falls every 1.14 s, so 105 beats a minute.
    func testClockFollowsRealSong() {
        let hits: [(Double, Float)] = [(0.000, 1.00), (0.427, 0.35), (0.725, 0.93), (1.067, 0.27), (1.621, 0.34), (2.101, 0.52), (2.443, 0.34), (2.912, 0.20), (3.445, 0.45), (3.872, 0.32), (4.160, 0.38), (5.056, 0.24), (5.344, 0.78), (6.432, 0.32), (7.584, 1.00), (8.725, 0.59), (9.579, 0.25), (9.877, 0.59), (10.336, 0.26), (11.008, 0.36), (11.296, 0.40), (11.861, 0.36), (12.160, 0.25), (12.715, 0.27), (13.312, 0.64), (14.155, 0.33), (14.581, 0.43), (15.019, 0.70), (15.349, 0.34), (15.701, 0.42), (16.448, 0.27), (16.747, 0.49), (17.877, 1.00), (19.019, 1.00), (20.149, 1.00), (21.291, 0.70), (22.443, 0.87), (23.296, 0.38), (23.584, 1.00), (24.352, 0.23), (24.725, 0.38), (25.013, 0.57), (25.312, 0.31), (25.611, 0.29), (25.952, 0.25), (26.443, 0.38), (26.741, 0.40), (27.051, 0.47), (28.149, 1.00), (29.291, 0.84), (30.443, 1.00), (31.584, 0.94), (32.736, 0.87), (33.867, 0.89), (35.467, 0.16), (36.149, 0.80), (36.437, 0.44), (37.024, 0.22), (37.312, 0.25), (38.197, 0.25), (38.485, 0.88), (39.584, 0.75)]
        let c = BeatClock(); var settled: [Double] = []
        for h in hits { c.advance(to: h.0); c.hit(at: h.0, strength: h.1); if h.0 > 8 { settled.append(c.bpm) } }
        XCTAssertFalse(settled.isEmpty)
        for b in settled { XCTAssertEqual(b, 105.5, accuracy: 4) }
    }
    /// With the tempo known, the beat is found within 4 seconds even with strong drums between the beats.
    func testKnownTempoLocksFast() {
        for start in [0.1, 0.27, 0.45] {
            let c = BeatClock(expected: 114), gap = 60 / 113.8
            for bar in 0..<12 { for (b, s) in [(0.0, 0.9), (1.5, 0.5), (2.0, 0.6), (2.75, 0.35), (3.0, 0.4)] as [(Double, Float)] {
                let t = start + (Double(bar) * 4 + b) * gap
                c.advance(to: t); c.hit(at: t, strength: s)
                if t > 4 { let at = c.beats(at: start + Double(bar) * 4 * gap); XCTAssertEqual(at, at.rounded(), accuracy: 0.13, "\(start) \(t)"); XCTAssertEqual(c.bpm, 113.8, accuracy: 2) }
            } }
        }
    }
    func testClockFallsBackWithoutSound() {
        let c = BeatClock(); for i in 0...60 { _ = c.advance(to: Double(i) / 6) }
        XCTAssertEqual(c.beats(at: 10), 10 * BeatClock.fallbackBPM / 60, accuracy: 0.3)
    }
}
