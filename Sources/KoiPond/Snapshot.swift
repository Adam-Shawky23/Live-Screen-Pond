import AppKit
import Metal
import simd
import KoiCore

/// Draws the pond without opening the wallpaper, for the pictures and videos in the README.
final class Studio {
    static let width = 3420, height = 2214
    private let renderer: Renderer, texture: MTLTexture
    private var time: Float = 0, lastBeat = 0
    private(set) var pixels = [UInt8](repeating: 0, count: width * height * 4)   // blue, green, red, unused
    let pond = Pond(size: SIMD2(1710, 1107), count: 13, seed: 7, hasSinger: true)

    init() throws {
        guard let r = try Renderer() else { fatalError("No graphics device") }
        renderer = r
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.format, width: Self.width, height: Self.height, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = .shared
        texture = r.device.makeTexture(descriptor: d)!
    }

    func run(_ seconds: Float, each: (() -> Void)? = nil) {
        for _ in 0..<Int((seconds * 60).rounded()) {
            time += 1 / 60
            let b = Double(time) * 1.8, slow = pond.show == .cinema
            if pond.dancing, Int(b) != lastBeat { lastBeat = Int(b); if lastBeat % (slow ? 4 : 2) == 0 { slow ? pond.rippleFromStar() : pond.addRipple(strength: 1) } }
            pond.step(dt: 1 / 60, beats: b)
            each?()
        }
    }

    func draw() {
        let c = renderer.queue.makeCommandBuffer()!
        renderer.draw(pond, time: time, mouth: 0.5 + 0.5 * sin(time * 9), into: texture, commands: c); c.commit(); c.waitUntilCompleted()
        texture.getBytes(&pixels, bytesPerRow: Self.width * 4, from: MTLRegionMake2D(0, 0, Self.width, Self.height), mipmapLevel: 0)
    }

    /// A white dot with a dark edge where the mouse is.
    func drawMouse(at p: V2) {
        let c = p * 2, r: Float = 24
        for y in Int(c.y - r)...Int(c.y + r) where y >= 0 && y < Self.height {
            for x in Int(c.x - r)...Int(c.x + r) where x >= 0 && x < Self.width {
                let d = simd_distance(V2(Float(x), Float(y)), c); guard d < r else { continue }
                for k in 0..<3 { pixels[(y * Self.width + x) * 4 + k] = d < r - 6 ? 255 : 40 }
            }
        }
    }
}

/// KoiPond --snapshot out.png <seconds swimming> <seconds dancing> [slow]
/// A negative dancing time catches four fish instead and waits that long.
func saveSnapshot(_ path: String, swim: Float, dance: Float, show: Pond.Show = .party) throws {
    let s = try Studio(), w = Studio.width, h = Studio.height
    s.run(swim)
    if dance < 0 { for i in [0, 2, 4, 7] { s.pond.click(at: s.pond.fish[i].pos) }; s.run(-dance) }
    if dance > 0 { s.pond.show = show; s.pond.dancing = true; s.run(dance) }
    s.draw()
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: info, provider: CGDataProvider(data: Data(s.pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

/// KoiPond --film <mouse|party|slow> <start second> <seconds>
/// Writes plain 30 fps frames to standard output, for ffmpeg. See media.sh.
func film(_ scene: String, from: Float, seconds: Float) throws {
    let s = try Studio(), out = FileHandle.standardOutput
    s.run(12)
    if scene != "mouse" { s.pond.show = scene == "slow" ? .cinema : .party; s.pond.dancing = true }
    s.run(from)
    var mouse = V2(-40, 520), caught = false, t: Float = 0
    for _ in 0..<Int(seconds * 30) {
        s.run(1 / 30) {
            t += 1 / 60
            guard scene == "mouse", t > 1.5 else { return }
            if let f = s.pond.fish.first(where: \.isCaught) { caught = true; mouse += (simd_clamp(f.pos + V2(170, -150), V2(60, 60), s.pond.size - 60) - mouse) * 0.03 }
            if caught { s.pond.pointer = nil; return }   // leave it alone
            if t < 4 {   // sweep through the group, so they scatter
                let x = (t - 1.5) / 2.5; mouse = V2(-40 + 1160 * x, 520 + 230 * sin(x * 4.5))
            } else {     // then chase the nearest one until it is caught
                let f = s.pond.fish.min { simd_distance($0.pos, mouse) < simd_distance($1.pos, mouse) }!
                let d = f.pos - mouse, l = simd_length(d)
                if l > 0.1 { mouse += d / l * min(l, 10) }
            }
            s.pond.pointer = mouse
        }
        s.draw()
        if scene == "mouse" { s.drawMouse(at: mouse) }
        try out.write(contentsOf: Data(s.pixels))
    }
}
