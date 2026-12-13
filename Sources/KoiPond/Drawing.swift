import CoreGraphics
import Foundation
import Metal

/// A picture drawn on the processor and shown by the graphics chip without copying.
/// Uses three buffers in turn, so a frame being shown is never drawn over.
final class Canvas {
    let size: CGSize
    private var pages: [(CGContext, MTLTexture, MTLBuffer)] = []
    private var at = 0

    init?(device: MTLDevice, size: CGSize, scale: CGFloat, pages count: Int = 3) {
        self.size = size
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let align = device.minimumLinearTextureAlignment(for: Renderer.format), row = (w * 4 + align - 1) / align * align
        for _ in 0..<count {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.format, width: w, height: h, mipmapped: false)
            d.storageMode = .shared
            guard let b = device.makeBuffer(length: row * h, options: .storageModeShared), let t = b.makeTexture(descriptor: d, offset: 0, bytesPerRow: row),
                  let c = CGContext(data: b.contents(), width: w, height: h, bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            c.scaleBy(x: scale, y: scale)
            c.setLineCap(.round); c.setLineJoin(.round)
            pages.append((c, t, b))
        }
    }

    /// Clears the next page and draws on it. The origin is the bottom left and y points up.
    func draw(_ body: (CGContext) -> Void) -> MTLTexture {
        at = (at + 1) % pages.count
        let (c, t, _) = pages[at]
        c.clear(CGRect(origin: .zero, size: size))
        c.saveGState(); body(c); c.restoreGState()
        return t
    }
}

typealias P = CGPoint

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
func ease(_ x: CGFloat) -> CGFloat { let c = max(0, min(1, x)); return c * c * (3 - 2 * c) }

/// A smooth closed shape through the given points.
func blob(_ p: [P]) -> CGPath {
    let path = CGMutablePath(), n = p.count
    path.move(to: p[0])
    for i in 0..<n {
        let a = p[(i + n - 1) % n], b = p[i], c = p[(i + 1) % n], d = p[(i + 2) % n]
        path.addCurve(to: c, control1: P(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6), control2: P(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
    }
    path.closeSubpath()
    return path
}
func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil) }

/// A limb that bends at `mid` and gets thinner towards the end.
func limb(_ a: P, _ mid: P, _ b: P, _ w0: CGFloat, _ w1: CGFloat) -> CGPath {
    var l: [P] = [], r: [P] = []
    for i in 0...10 {
        let t = CGFloat(i) / 10, u = 1 - t
        let p = P(x: u * u * a.x + 2 * u * t * mid.x + t * t * b.x, y: u * u * a.y + 2 * u * t * mid.y + t * t * b.y)
        let dx = 2 * u * (mid.x - a.x) + 2 * t * (b.x - mid.x), dy = 2 * u * (mid.y - a.y) + 2 * t * (b.y - mid.y), m = max(0.01, hypot(dx, dy))
        let w = mix(w0, w1, t) / 2
        l.append(P(x: p.x - dy / m * w, y: p.y + dx / m * w)); r.append(P(x: p.x + dy / m * w, y: p.y - dx / m * w))
    }
    // Round ends are drawn as part of the outline, so shapes never cut holes in each other.
    let path = CGMutablePath()
    path.move(to: l[0])
    for q in l.dropFirst() { path.addLine(to: q) }
    let tip = atan2(b.y - mid.y, b.x - mid.x), root = atan2(mid.y - a.y, mid.x - a.x)
    path.addArc(center: b, radius: w1 / 2, startAngle: tip + .pi / 2, endAngle: tip - .pi / 2, clockwise: true)
    for q in r.reversed() { path.addLine(to: q) }
    path.addArc(center: a, radius: w0 / 2, startAngle: root - .pi / 2, endAngle: root - .pi * 1.5, clockwise: true)
    path.closeSubpath()
    return path
}
func curve(_ a: P, _ mid: P, _ b: P) -> CGPath { let p = CGMutablePath(); p.move(to: a); p.addQuadCurve(to: b, control: mid); return p }

func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, points: Int = 5, inner: CGFloat = 0.45, turn: CGFloat = .pi / 2) -> CGPath {
    let p = CGMutablePath()
    p.addLines(between: (0..<points * 2).map { i in
        let a = turn + CGFloat(i) * .pi / CGFloat(points), q = i % 2 == 0 ? r : r * inner
        return P(x: x + cos(a) * q, y: y + sin(a) * q)
    })
    p.closeSubpath()
    return p
}

extension CGContext {
    func fill(_ p: CGPath, _ c: CGColor) { addPath(p); setFillColor(c); fillPath(using: .winding) }
    func line(_ p: CGPath, _ c: CGColor, _ w: CGFloat) { addPath(p); setStrokeColor(c); setLineWidth(w); strokePath() }
    func line(_ p: [P], _ c: CGColor, _ w: CGFloat) { let m = CGMutablePath(); m.addLines(between: p); line(m, c, w) }
    func shade(_ p: CGPath, _ colors: [CGColor], from a: P, to b: P) {
        saveGState(); addPath(p); clip()
        drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        restoreGState()
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: CGColor) {
        let g = CGGradient(colorsSpace: nil, colors: [c, c.copy(alpha: 0)!] as CFArray, locations: nil)!
        drawRadialGradient(g, startCenter: P(x: x, y: y), startRadius: 0, endCenter: P(x: x, y: y), endRadius: r, options: [])
    }
    /// A soft flat shadow on the water.
    func pool(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ c: CGColor) {
        saveGState(); translateBy(x: x, y: y); scaleBy(x: 1, y: ry / rx); glow(0, 0, rx, c); restoreGState()
    }
    func clipped(_ p: CGPath, _ body: () -> Void) { saveGState(); addPath(p); clip(); body(); restoreGState() }
}
