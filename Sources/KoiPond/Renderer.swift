import Metal
import simd
import KoiCore

private struct Uniforms {
    var size = SIMD2<Float>(), time: Float = 0, scale: Float = 1
    var ripples = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var rippleCount: Int32 = 0, dark: Float = 0, spotCount: Int32 = 0
    var spots = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
}
private struct FishIn { var pos: SIMD2<Float>, heading, length, swim, bend, kind, seed, roll, hip, lift, stand, mouth: Float, arms: SIMD2<Float> }
private struct PadIn { var pos: SIMD2<Float>, radius, angle, flower: Float, pad: Float = 0 }

final class Renderer {
    let device: MTLDevice, queue: MTLCommandQueue
    static let format = MTLPixelFormat.bgra8Unorm
    private let water, copy, fish, pads, picture, light: MTLRenderPipelineState
    private let outfits: Outfits
    private var waterTexture: MTLTexture?

    init?() throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(), let o = Outfits(device: d) else { return nil }
        device = d; queue = q; outfits = o
        let lib = try d.makeLibrary(source: shaderSource, options: nil)
        func pipe(_ v: String, _ f: String, blend: Bool, change: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = { _ in }) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f)
            let c = p.colorAttachments[0]!; c.pixelFormat = Renderer.format
            if blend {
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            change(p.colorAttachments[0]!)
            return try d.makeRenderPipelineState(descriptor: p)
        }
        water = try pipe("fullVertex", "waterFragment", blend: false)
        copy = try pipe("fullVertex", "copyFragment", blend: false)
        fish = try pipe("fishVertex", "fishFragment", blend: true)
        pads = try pipe("padVertex", "padFragment", blend: true)
        picture = try pipe("pictureVertex", "pictureFragment", blend: true)
        light = try pipe("fullVertex", "lightFragment", blend: true) { $0.destinationRGBBlendFactor = .sourceAlpha }
    }

    /// Draws one frame. `time` drives the water; fish come from the pond.
    func draw(_ pond: Pond, time: Float, mouth: Float = 0, into target: MTLTexture, commands: MTLCommandBuffer) {
        var u = Uniforms()
        u.size = pond.size; u.time = time; u.scale = Float(target.width) / pond.size.x
        u.rippleCount = Int32(pond.ripples.count)
        withUnsafeMutableBytes(of: &u.ripples) { raw in
            let r = raw.bindMemory(to: SIMD4<Float>.self)
            for (i, x) in pond.ripples.prefix(6).enumerated() { let c = x.pos ?? pond.size / 2; r[i] = SIMD4(x.age, x.strength, c.x, c.y) }
        }
        u.dark = pond.dark * pond.dark * (3 - 2 * pond.dark)
        let spots = pond.spotlights; u.spotCount = Int32(min(3, spots.count))
        withUnsafeMutableBytes(of: &u.spots) { raw in
            let r = raw.bindMemory(to: SIMD4<Float>.self)
            for (i, x) in spots.prefix(3).enumerated() { r[i] = SIMD4(x.pos.x, x.pos.y, x.radius, x.power) }
        }
        let n = MemoryLayout<Uniforms>.stride

        // Water is soft, so it is drawn at one pixel per point to save power.
        let w = max(1, Int(pond.size.x)), h = max(1, Int(pond.size.y))
        if waterTexture?.width != w || waterTexture?.height != h {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: w, height: h, mipmapped: false)
            t.usage = [.renderTarget, .shaderRead]; t.storageMode = .private
            waterTexture = device.makeTexture(descriptor: t)
        }
        guard let waterTexture else { return }
        func pass(_ t: MTLTexture) -> MTLRenderCommandEncoder? {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = t; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store
            return commands.makeRenderCommandEncoder(descriptor: p)
        }
        if let e = pass(waterTexture) {
            e.setRenderPipelineState(water); e.setFragmentBytes(&u, length: n, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        }
        guard let e = pass(target) else { return }
        e.setVertexBytes(&u, length: n, index: 0); e.setFragmentBytes(&u, length: n, index: 0)
        e.setRenderPipelineState(copy); e.setFragmentTexture(waterTexture, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        let s = pond.size
        // Fish in the middle go last, and the higher a jump the later, so they are drawn on top.
        let order = pond.fish.indices.sorted { a, b in let f = pond.fish[a], g = pond.fish[b]; return (f.isSolo ? 1 + f.lift : 0, a) < (g.isSolo ? 1 + g.lift : 0, b) }
        let koi = order.map { i -> FishIn in
            let f = pond.fish[i]
            return FishIn(pos: f.pos, heading: f.heading, length: f.length, swim: f.swim, bend: f.bend, kind: Float(f.kind), seed: f.seed, roll: f.roll, hip: f.hip, lift: f.lift,
                          stand: f.stand, mouth: mouth, arms: f.arms)
        }
        func pad(_ x: Float, _ y: Float, _ r: Float, _ a: Float, _ f: Float) -> PadIn {
            PadIn(pos: s * SIMD2(x, y) + SIMD2(sin(time * 0.21 + a), cos(time * 0.17 + a)) * 6, radius: r, angle: a + 0.12 * sin(time * 0.13 + a), flower: f)
        }
        let leaves = [pad(0.80, 0.13, 54, 0.6, 0), pad(0.885, 0.235, 40, 2.9, 1), pad(0.93, 0.80, 58, 4.4, 0)]
        func layer(_ p: MTLRenderPipelineState, _ bytes: UnsafeRawBufferPointer, strip: Int, count: Int, shadow: Float) {
            guard count > 0 else { return }
            var sh = shadow
            e.setRenderPipelineState(p)
            e.setVertexBytes(bytes.baseAddress!, length: bytes.count, index: 1); e.setVertexBytes(&sh, length: 4, index: 2)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: strip, instanceCount: count)
        }
        // Whoever stands gets a leaf to stand on, and the singer a microphone.
        var before: [Sprite] = [], after: [Sprite] = []
        for f in pond.fish where f.stand > 0 {
            let w = f.length * 1.15 * f.stand, h = w * Float(Outfits.padSize.height / Outfits.padSize.width)
            before.append(Sprite(texture: outfits.pad, origin: pond.feet(f) - SIMD2(w / 2, h * 0.5), size: SIMD2(w, h), alpha: min(1, f.stand * 2)))
        }
        if let i = pond.singer, pond.singing > 0 {
            let f = pond.fish[i], h = f.length * Pond.standingSize, w = h / 2, foot = pond.singerSpot + SIMD2(0, f.length * 0.57 * Pond.standingSize)
            after.append(Sprite(texture: outfits.microphone, origin: foot - SIMD2(w / 2, h - 4), size: SIMD2(w, h), alpha: f.stand))
        }
        func show(_ sprites: [Sprite]) {
            if !sprites.isEmpty { e.setRenderPipelineState(picture) }
            for p in sprites {
                var box = SIMD4<Float>(p.origin.x, p.origin.y, p.size.x, p.size.y), alpha = p.alpha
                e.setVertexBytes(&box, length: 16, index: 1); e.setFragmentBytes(&alpha, length: 4, index: 1); e.setFragmentTexture(p.texture, index: 0)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        show(before)
        e.setFragmentTexture(outfits.singer, index: 0)
        koi.withUnsafeBytes { b in
            layer(fish, b, strip: 58, count: koi.count, shadow: 1); layer(fish, b, strip: 58, count: koi.count, shadow: 0)
        }
        leaves.withUnsafeBytes { b in
            layer(pads, b, strip: 4, count: leaves.count, shadow: 1); layer(pads, b, strip: 4, count: leaves.count, shadow: 0)
        }
        show(after)
        if u.dark > 0 { e.setRenderPipelineState(light); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        e.endEncoding()
    }
}
