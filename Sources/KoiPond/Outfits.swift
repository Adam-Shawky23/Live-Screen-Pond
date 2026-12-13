import CoreGraphics
import Metal

/// Clothes for the singer, who stands up. They are painted flat, head up, in the fish's own measurements,
/// and the fish shader wraps them on, so they bend with the body.
final class Outfits {
    static let size = CGSize(width: 0.60 * L, height: 1.12 * L)   // the shader uses the same area: x -0.64...0.48, y -0.30...0.30
    private static let L: CGFloat = 600                            // one fish length
    let singer, pad, microphone: MTLTexture
    static let padSize = CGSize(width: 150, height: 60), microphoneSize = CGSize(width: 0.5 * 300, height: 300)

    init?(device: MTLDevice) {
        func paint(_ s: CGSize, _ scale: CGFloat, _ body: (CGContext) -> Void) -> MTLTexture? { Canvas(device: device, size: s, scale: scale, pages: 1)?.draw(body) }
        func wear(_ body: @escaping (CGContext) -> Void) -> MTLTexture? {
            paint(Self.size, 1) { $0.translateBy(x: Self.size.width / 2, y: 0.64 * Self.L); body($0) }
        }
        guard let a = wear(Self.jacket), let d = paint(Self.padSize, 3, Self.lilyPad), let e = paint(Self.microphoneSize, 3, Self.stand) else { return nil }
        singer = a; pad = d; microphone = e
    }

    /// Half the body's width at x, as in the shader's bodyWidth, in painting units.
    private static func half(_ x: CGFloat) -> CGFloat {
        let t = ease((x + 0.36) / 0.50)
        return L * (x > 0.14 ? 0.112 * sqrt(max(0, 1 - pow((x - 0.14) / 0.29, 2.4))) : mix(0.022, 0.112, t))
    }
    /// The part of the body between two heights, a little wider than the skin.
    private static func wrap(_ from: CGFloat, _ to: CGFloat, loose: CGFloat, side: CGFloat = 0, inner: CGFloat = 0) -> CGPath {
        let xs = (0...16).map { from + (to - from) * CGFloat($0) / 16 }, p = CGMutablePath()
        let l: [P], r: [P]
        if side == 0 { l = xs.map { P(x: -half($0) - loose, y: $0 * L) }; r = xs.map { P(x: half($0) + loose, y: $0 * L) } }
        else { l = xs.map { P(x: side * inner, y: $0 * L) }; r = xs.map { P(x: side * (half($0) + loose), y: $0 * L) } }
        p.addLines(between: l + r.reversed()); p.closeSubpath()
        return p
    }

    // Black jacket with a fur collar, open over a black shirt, gold chain, dark jeans.
    private static func jacket(_ c: CGContext) {
        let jeans = wrap(-0.33, -0.10, loose: 9)
        c.shade(jeans, [rgb(0x3C4A66), rgb(0x232C40)], from: P(x: -40, y: 0), to: P(x: 40, y: 0)); c.line(jeans, rgb(0x141A28), 3)
        c.line([P(x: 0, y: -0.14 * L), P(x: 0, y: -0.32 * L)], rgb(0x141A28), 3)
        c.fill(wrap(-0.13, 0.21, loose: 4), rgb(0x101013))
        for k in [-1.0, 1.0] as [CGFloat] {
            let coat = wrap(-0.16, 0.21, loose: 11, side: k, inner: 17)
            c.shade(coat, [rgb(0x43434E), rgb(0x1B1B21)], from: P(x: k * 12, y: 0), to: P(x: k * 76, y: 0)); c.line(coat, rgb(0x08080A), 3)
            c.line([P(x: k * 18, y: -0.155 * L), P(x: k * 18, y: 0.17 * L)], rgb(0xC9CDD6), 3)   // zip
            c.line([P(x: k * 34, y: -0.05 * L), P(x: k * 48, y: 0.0 * L)], rgb(0x0B0B0E), 4)     // pocket
        }
        for (w, col) in [(9.0, rgb(0x9C6A0C)), (5.5, rgb(0xFFD75E))] as [(CGFloat, CGColor)] { c.line(curve(P(x: -36, y: 0.20 * L), P(x: 0, y: 0.02 * L), P(x: 36, y: 0.20 * L)), col, w) }
        c.fill(star(0, 0.095 * L, 17), rgb(0xFFD34D)); c.line(star(0, 0.095 * L, 17), rgb(0x9C6A0C), 2)
        for i in 0...10 {
            let t = CGFloat(i) / 10, x = mix(-70, 70, t), y = 0.205 * L - sin(t * .pi) * 12
            c.fill(star(x, y, 19, points: 11, inner: 0.74, turn: t * 5), rgb(i % 2 == 0 ? 0x26252C : 0x45434F))
        }
    }

    /// A small leaf to stand on, with its shadow on the water.
    private static func lilyPad(_ c: CGContext) {
        c.pool(79, 24, 70, 22, rgb(0x00283C, 0.75))
        let leaf = CGMutablePath(), m = P(x: 75, y: 32)   // a gap at the back, like the other leaves
        leaf.move(to: m)
        for i in 0...60 { let a = 1.25 + CGFloat(i) / 60 * (2 * .pi - 0.35); leaf.addLine(to: P(x: m.x + cos(a) * 62, y: m.y + sin(a) * 19)) }
        leaf.closeSubpath()
        c.shade(leaf, [rgb(0x57993A), rgb(0x29702F)], from: P(x: 75, y: 51), to: P(x: 75, y: 13)); c.line(leaf, rgb(0x758535), 1.6)
        c.clipped(leaf) { for i in 0..<14 { let a = CGFloat(i) * .pi / 7; c.line([m, P(x: m.x + cos(a) * 54, y: m.y + sin(a) * 16)], rgb(0x8CC25B, 0.55), 0.9) } }
    }

    /// Microphone on a stand. 300 units are one fish length; the middle of the bottom edge is where the fish stands.
    private static func stand(_ c: CGContext) {
        c.translateBy(x: 75, y: 6)
        let foot = P(x: 58, y: 6), top = P(x: 55, y: 246), mic = P(x: 26, y: 262)
        c.fill(oval(foot.x, foot.y, 15, 4.5), rgb(0x0C0D10)); c.fill(oval(foot.x, foot.y + 1.5, 13, 3.4), rgb(0x3A3D45))
        for (w, col) in [(5.0, rgb(0x15161A)), (2.0, rgb(0xB9BEC9))] as [(CGFloat, CGColor)] { c.line([foot, top, P(x: mic.x + 10, y: mic.y - 4)], col, w) }
        c.fill(oval(top.x, top.y, 4, 4), rgb(0x2A2C33))
        c.saveGState(); c.translateBy(x: mic.x, y: mic.y); c.rotate(by: 1.15)
        c.fill(CGPath(roundedRect: CGRect(x: -4, y: -20, width: 8, height: 20), cornerWidth: 3, cornerHeight: 3, transform: nil), rgb(0x1B1C21))
        c.shade(oval(0, 4, 8.5, 9.5), [rgb(0xF4F6FA), rgb(0x757B87)], from: P(x: -6, y: 10), to: P(x: 6, y: -4))
        c.line([P(x: -7.6, y: 0), P(x: 7.6, y: 0)], rgb(0xF2B632), 2.6)
        c.restoreGState()
    }
}

/// A flat picture placed in the pond.
struct Sprite { var texture: MTLTexture, origin: SIMD2<Float>, size: SIMD2<Float>, alpha: Float }
