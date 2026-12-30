import AppKit
import Metal
import MetalPerformanceShaders
import MetalFX
import simd
import PoolCore

struct Uniforms {
    var vp = float4x4(), cam = F4(), right = F4(), up = F4(), fwd = F4(), cloth = F4(), wood = F4(), trim = F4(), lamp = F4(), sky = F4(), table = F4()
    typealias Six = (F4, F4, F4, F4, F4, F4); typealias Sixteen = (F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4)
    var mouth: Six = (F4(), F4(), F4(), F4(), F4(), F4()), balls: Sixteen = Uniforms.none, tint: Sixteen = Uniforms.none, posts: (F4, F4, F4, F4) = (F4(), F4(), F4(), F4()), sh: (F4, F4, F4, F4, F4, F4, F4, F4, F4) = (F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4())
    static let none: Sixteen = (F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4())
}
struct Inst { var m = matrix_identity_float4x4, tint = F4(), more = F4() }
enum Shape: Int, CaseIterable { case sphere, ball, tube, cube, cue, disc, bell, cup }
/// A thing in the scene that can move.
struct Thing { var shape: Shape, i: Inst
    init(_ s: Shape, _ m: float4x4, _ c: F3 = F3(1, 1, 1), _ mat: Mat = .soft, glow: Float = 1, _ z: Float = 0, _ w: Float = 0) { shape = s; i = Inst(m: m, tint: F4(c, 1), more: F4(mat.rawValue, glow, z, w)) } }
struct Frame {
    var camera = Camera(), time: Float = 0, room = 0, things: [Thing] = [], lines = Mesh(), sparks: [Thing] = [], people: [Human] = []
    /// Only the things, on nothing: for pictures of single things.
    var bare = false
    /// Balls to draw: number, middle, how it is turned.
    var balls: [(n: Int, p: F3, q: simd_quatf)] = [], posts: [(p: V2, hit: Float)] = [], tint = F3(1, 1, 1), focus: Float = 1.5, shock: Float = 0, blur: Float = 0
    /// What a prank does to the eyes: seeing double, swimming, blacking out, and the colours left by a flash.
    var daze = F4()
}
/// How finely to draw, from half to all of the screen. It goes down only when frames are really being missed.
struct Sharpness {
    private(set) var scale = 0.75; private var good = 0, bad = 0, limit = 1.0, waited = 0
    mutating func step(fps: Double, goal: Double, gpu: Double) {
        waited += 1; if waited > 40 { limit = 1; waited = 0 }; if fps < goal * 0.93 && gpu > 550 / goal { bad += 1; good = 0 } else if fps > goal * 0.97 { good += 1; bad = 0 } else { good = 0 }
        if bad >= 2 { limit = max(0.55, scale - 0.08); scale = limit; bad = 0; waited = 0 } else if good >= 3 && scale + 0.05 <= limit + 0.001 { scale += 0.05; good = 0 } }
}

final class Renderer {
    let device: MTLDevice, queue: MTLCommandQueue; var renderScale = 0.75; private(set) var gpuMS = 0.0
    private var pipes: [String: MTLRenderPipelineState] = [:], write: MTLDepthStencilState, look: MTLDepthStencilState, blurs: [MPSImageGaussianBlur]
    private var targets: (color: MTLTexture, depth: MTLTexture, hdr: MTLTexture, half: MTLTexture, soft: MTLTexture, bright: MTLTexture, wide: MTLTexture, out: MTLTexture, far: MTLTexture)?, scaler: MTLFXSpatialScaler?, outSize = SIMD2(0, 0)
    private var shapes: [(MTLBuffer, Int)] = [], table: (MTLBuffer, Int), bodies: [(MTLBuffer, MTLBuffer, [(Int, Int)])] = [], noise: MTLTexture, digits: MTLTexture, art: [String: MTLTexture] = [:], lights: [[F4]] = [], back: MTLDepthStencilState, loading = Set<String>(), shown = -1, spare: [MTLBuffer], ring = 0; private let gate = DispatchSemaphore(value: 3)

    init(_ source: URL? = nil) throws {
        struct No: Error, CustomStringConvertible { let description: String }
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw No(description: "This Mac has no Metal graphics") }; device = d; queue = q
        let url = source ?? Bundle.main.url(forResource: "Shaders", withExtension: "metal") ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/Shaders.metal"), lib = try d.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
        func depth(_ w: Bool) -> MTLDepthStencilState { let s = MTLDepthStencilDescriptor(); s.depthCompareFunction = .greater; s.isDepthWriteEnabled = w; return d.makeDepthStencilState(descriptor: s)! }; write = depth(true); look = depth(false); let bd = MTLDepthStencilDescriptor(); bd.depthCompareFunction = .greaterEqual; back = d.makeDepthStencilState(descriptor: bd)!
        func pipe(_ v: String, _ f: String, samples: Int = 1, color: MTLPixelFormat = .rgba16Float, blend: Bool = false, cover: Bool = false) throws -> MTLRenderPipelineState { let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); let k = MTLFunctionConstantValues(); var on = cover; k.setConstantValue(&on, type: .bool, index: 0); p.fragmentFunction = try lib.makeFunction(name: f, constantValues: k); p.rasterSampleCount = samples; let a = p.colorAttachments[0]!; a.pixelFormat = color; if blend { a.isBlendingEnabled = true; a.sourceRGBBlendFactor = .one; a.destinationRGBBlendFactor = .oneMinusSourceAlpha; a.destinationAlphaBlendFactor = .one }; if samples > 1 { p.depthAttachmentPixelFormat = .depth32Float }; p.isAlphaToCoverageEnabled = cover; return try d.makeRenderPipelineState(descriptor: p) }
        pipes = ["thing": try pipe("thingV", "thingF", samples: 4), "table": try pipe("thingV", "thingF", samples: 4, cover: true), "people": try pipe("skinV", "thingF", samples: 4), "line": try pipe("thingV", "lineF", samples: 4, blend: true), "back": try pipe("backV", "backF", samples: 4), "small": try pipe("fullV", "smallF"), "bright": try pipe("fullV", "brightF"), "finish": try pipe("fullV", "finishF", color: .bgra8Unorm)]
        blurs = [Float(1.5), 13].map { let b = MPSImageGaussianBlur(device: d, sigma: $0); b.edgeMode = .clamp; return b }
        func buf(_ m: Mesh) -> (MTLBuffer, Int) { (d.makeBuffer(bytes: m.v, length: m.v.count * MemoryLayout<Vert>.stride, options: .storageModeShared)!, m.v.count) }
        shapes = [buf(.sphere(8)), buf(.sphere(40)), buf(.tube()), buf(.cube()), buf(.cue()), buf(.disc()), buf(.bell()), buf(.cup())]; table = buf(.table())
        noise = Self.texture(d, q, Paint.noise(), 256, 256, .rgba8Unorm); digits = Self.texture(d, q, Paint.digits(), 2048, 2048, .rgba8Unorm); spare = (0..<3).map { _ in d.makeBuffer(length: 1 << 20, options: .storageModeShared)! }; lights = Room.all.map { Paint.light($0.art + ".light") }
        if let p = try? Data(contentsOf: Paint.file("people.bin")) { var o = 0; func int() -> Int { let v = p.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }; o += 4; return Int(v) }; for _ in 0..<2 { let v = int(), i = int(), parts = (0..<14).map { _ in (int(), int()) }; let a = p.withUnsafeBytes { d.makeBuffer(bytes: $0.baseAddress! + o, length: v * 24, options: .storageModeShared)! }; o += v * 24; let b = p.withUnsafeBytes { d.makeBuffer(bytes: $0.baseAddress! + o, length: i * 4, options: .storageModeShared)! }; o += i * 4; bodies.append((a, b, parts)) } }
        for n in ["rosewood", "walnut", "wool", "wool_n", "leather", "leather_n"] { let p = Paint.picture(n + ".jpg"); art[n] = Self.texture(d, q, p.px, p.w, p.h, n.hasSuffix("_n") ? .rgba8Unorm : .rgba8Unorm_srgb) }
    }
    private static func texture(_ d: MTLDevice, _ q: MTLCommandQueue, _ b: [UInt8], _ w: Int, _ h: Int, _ f: MTLPixelFormat) -> MTLTexture {
        let t = d.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: true))!; t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: b, bytesPerRow: f == .r8Unorm ? w : w * 4); let c = q.makeCommandBuffer()!, e = c.makeBlitCommandEncoder()!; e.generateMipmaps(for: t); e.endEncoding(); c.commit(); return t
    }
    /// The picture of a room. A new one loads in the background while the old one stays up, and only one is kept.
    private func room(_ k: Int, wait: Bool) -> (Int, MTLTexture) {
        func load(_ n: String) -> (MTLTexture, MTLTexture) { let p = Paint.picture(n + ".jpg"), g = Paint.gray(n + "_fine.jpg"); return (Self.texture(device, queue, p.px, p.w, p.h, .rgba8Unorm), Self.texture(device, queue, g.px, g.w, g.h, .r8Unorm)) }; func drop() { for (i, r) in Room.all.enumerated() where i != k { art[r.art] = nil; art[r.art + "+"] = nil } }; let n = Room.all[k].art
        if let t = art[n] { if shown != k { drop(); shown = k }; return (k, t) }
        if shown < 0 || wait { drop(); let t = load(n); art[n] = t.0; art[n + "+"] = t.1; shown = k; return (k, t.0) }
        if loading.insert(n).inserted { DispatchQueue.global(qos: .userInitiated).async { let t = load(n); DispatchQueue.main.async { self.art[n] = t.0; self.art[n + "+"] = t.1; self.loading.remove(n) } } }; return (shown, art[Room.all[shown].art]!)
    }
    private func fit(_ w: Int, _ h: Int, _ out: SIMD2<Int>) {
        guard targets == nil || targets!.color.width != w || targets!.color.height != h || outSize != out else { return }; outSize = out
        func t(_ f: MTLPixelFormat, _ w: Int, _ h: Int, _ n: Int = 1, _ u: MTLTextureUsage = [.renderTarget, .shaderRead]) -> MTLTexture { let q = MTLTextureDescriptor(); q.pixelFormat = f; q.width = w; q.height = h; q.usage = u; q.storageMode = n > 1 ? .memoryless : .private; if n > 1 { q.textureType = .type2DMultisample; q.sampleCount = n }; return device.makeTexture(descriptor: q)! }
        targets = (t(.rgba16Float, w, h, 4, .renderTarget), t(.depth32Float, w, h, 4, .renderTarget), t(.rgba16Float, w, h), t(.rgba16Float, w / 3, h / 3), t(.rgba16Float, w / 3, h / 3, 1, [.shaderRead, .shaderWrite]), t(.rgba16Float, w / 3, h / 3), t(.rgba16Float, w / 3, h / 3, 1, [.shaderRead, .shaderWrite]), t(.bgra8Unorm, w, h), t(.depth32Float, w, h)); scaler = nil
        if out.x > w, MTLFXSpatialScalerDescriptor.supportsDevice(device) { let d = MTLFXSpatialScalerDescriptor(); d.inputWidth = w; d.inputHeight = h; d.outputWidth = out.x; d.outputHeight = out.y; d.colorTextureFormat = .bgra8Unorm; d.outputTextureFormat = .bgra8Unorm; d.colorProcessingMode = .perceptual; scaler = d.makeSpatialScaler(device: device) }
    }
    /// Draws one picture into `target`. `present` is called with the commands before they are sent.
    func draw(_ f: Frame, into target: MTLTexture, wait: Bool = false, present: (MTLCommandBuffer) -> Void = { _ in }) {
        let out = SIMD2(target.width, target.height), w = max(Int(Double(out.x) * renderScale) & ~1, 64), h = max(Int(Double(out.y) * renderScale) & ~1, 64); fit(w, h, out); let T = targets!, (place, picture) = room(f.room, wait: wait), look_ = Room.all[place]
        gate.wait(); let c = queue.makeCommandBuffer()!; c.addCompletedHandler { [gate, weak self] b in gate.signal(); let ms = (b.gpuEndTime - b.gpuStartTime) * 1000; DispatchQueue.main.async { self?.gpuMS = ms } }
        let cam = f.camera, fwd = normalize(cam.look - cam.eye), flat = normalize(cross(fwd, abs(fwd.y) > 0.999 ? F3(0, 0, -1) : F3(0, 1, 0))), tall = cross(flat, fwd), right = flat * cos(cam.roll) + tall * sin(cam.roll), up = cross(right, fwd), ty = tan(cam.fov * .pi / 360), tx = ty * Float(w) / Float(h), near: Float = 0.05; var u = Uniforms()
        u.vp = perspective(tanX: tx, tanY: ty, near: near) * viewMatrix(eye: cam.eye, right: right, up: up, fwd: fwd); u.cam = F4(cam.eye, f.time); u.right = F4(right, tx); u.up = F4(up, ty); u.fwd = F4(fwd, near)
        u.cloth = F4(look_.cloth, Float(place)); u.wood = F4(look_.wood, look_.grain == "rosewood" ? 1 : 0); u.trim = F4(look_.trim, Float(min(f.posts.count, 4))); u.lamp = F4(look_.lamp, look_.exposure); u.sky = F4(look_.sky, look_.turn, look_.eye, look_.floor); u.table = F4(Float(Table.halfL), Float(Table.halfW), 0.183, 0.0515)
        withUnsafeMutableBytes(of: &u.sh) { b in let p = b.bindMemory(to: F4.self); for i in 0..<9 { p[i] = lights[place][i] } }
        withUnsafeMutableBytes(of: &u.mouth) { b in let p = b.bindMemory(to: F4.self); for (i, k) in Table.pockets.enumerated() { p[i] = F4(Float(k.c.x), Float(k.c.y), Float(k.r), 0) } }
        withUnsafeMutableBytes(of: &u.posts) { b in let p = b.bindMemory(to: F4.self); for (i, k) in f.posts.prefix(4).enumerated() { p[i] = F4(Float(k.p.x), 0, Float(k.p.y), 0) } }
        var things = f.things; withUnsafeMutableBytes(of: &u.balls) { b in withUnsafeMutableBytes(of: &u.tint) { t in let p = b.bindMemory(to: F4.self), t = t.bindMemory(to: F4.self); for (i, k) in f.balls.prefix(16).enumerated() { p[i] = F4(k.p, 1); t[i] = F4(k.n > 8 ? mix3(ballColors[k.n], ballColors[0], 0.4) : ballColors[k.n], 1) } } }
        let R = Float(Table.R); for (i, b) in f.balls.enumerated() { things.append(Thing(.ball, move(b.p) * float4x4(b.q) * size(F3(repeating: R)), ballColors[b.n], .ball, Float(b.n), i < 16 ? Float(i) : -1)) }
        for k in f.posts { things.append(Thing(.tube, move(F3(Float(k.p.x), 0, Float(k.p.y))) * size(F3(Float(Sim.postR), 0.075, Float(Sim.postR))), F3(1, 1, 1), .post, glow: k.hit)) }
        let buf = spare[ring]; ring = (ring + 1) % 3; var used = 0
        func put<X>(_ a: [X]) -> Int? { let n = a.count * MemoryLayout<X>.stride; guard n > 0, used + n <= buf.length else { return nil }; a.withUnsafeBytes { buf.contents().advanced(by: used).copyMemory(from: $0.baseAddress!, byteCount: n) }; let at = used; used = (used + n + 255) & ~255; return at }
        let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = T.color; p.colorAttachments[0].resolveTexture = T.hdr; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1); p.colorAttachments[0].storeAction = .multisampleResolve; p.depthAttachment.texture = T.depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 0; p.depthAttachment.resolveTexture = T.far; p.depthAttachment.depthResolveFilter = .sample0; p.depthAttachment.storeAction = .multisampleResolve
        let e = c.makeRenderCommandEncoder(descriptor: p)!; e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2); e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2); e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(digits, index: 1); for (i, t) in [picture, art[look_.grain]!, art["wool"]!, art["wool_n"]!, art["leather"]!, art["leather_n"]!].enumerated() { e.setFragmentTexture(t, index: i + 2) }; e.setFragmentTexture(art[Room.all[place].art + "+"], index: 8); e.setDepthStencilState(write); e.setRenderPipelineState(pipes["thing"]!)
        func group(_ l: [Thing]) { for s in Shape.allCases { let i = l.filter { $0.shape == s }.map(\.i); guard let at = put(i) else { continue }; let m = shapes[s.rawValue]; e.setVertexBuffer(m.0, offset: 0, index: 0); e.setVertexBuffer(buf, offset: at, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: m.1, instanceCount: i.count) } }
        group(things)
        if !f.people.isEmpty, bodies.count == 2 { e.setRenderPipelineState(pipes["people"]!); for q in f.people { guard let at = put(q.rows) else { continue }; let b = bodies[simd_distance(q.at, cam.eye) < 3 ? 0 : 1]; e.setVertexBuffer(b.0, offset: 0, index: 0); e.setVertexBuffer(buf, offset: at, index: 1); for (k, r) in b.2.enumerated() where r.1 > 0 && !q.hidden.contains(k) { e.drawIndexedPrimitives(type: .triangle, indexCount: r.1, indexType: .uint32, indexBuffer: b.1, indexBufferOffset: r.0 * 4) } } }
        var one = Inst(); one.more.y = 3; if !f.bare { e.setVertexBytes(&one, length: MemoryLayout<Inst>.stride, index: 1); e.setRenderPipelineState(pipes["table"]!); e.setVertexBuffer(table.0, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: table.1); e.setRenderPipelineState(pipes["back"]!); e.setDepthStencilState(back); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        e.setRenderPipelineState(pipes["line"]!); e.setDepthStencilState(look); if let at = put(f.lines.v) { one.more = F4(12, 0, 0.35, 0); e.setVertexBytes(&one, length: MemoryLayout<Inst>.stride, index: 1); e.setVertexBuffer(buf, offset: at, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: f.lines.v.count) }; group(f.sparks); e.endEncoding()
        func full(_ n: String, _ t: MTLTexture, _ tex: [MTLTexture]) { let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = t; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store; let e = c.makeRenderCommandEncoder(descriptor: p)!; e.setRenderPipelineState(pipes[n]!); e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2); var fx = F4(f.focus, f.shock, f.blur, f.bare ? 1 : 0); e.setFragmentBytes(&fx, length: 16, index: 3); var daze = f.daze; e.setFragmentBytes(&daze, length: 16, index: 4); for (i, x) in tex.enumerated() { e.setFragmentTexture(x, index: i) }; e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding() }
        if f.blur > 0 { full("small", T.half, [T.hdr, T.far]); blurs[0].encode(commandBuffer: c, sourceTexture: T.half, destinationTexture: T.soft) }; full("bright", T.bright, [T.hdr]); blurs[1].encode(commandBuffer: c, sourceTexture: T.bright, destinationTexture: T.wide)
        if let s = scaler { full("finish", T.out, [T.hdr, T.soft, T.wide, T.far]); let direct = target.storageMode == .private && target.usage.contains(.renderTarget) && !target.isFramebufferOnly; let q: MTLTexture; if direct { q = target } else { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: out.x, height: out.y, mipmapped: false); d.usage = [.renderTarget, .shaderRead, .shaderWrite]; d.storageMode = .private; q = device.makeTexture(descriptor: d)! }; s.colorTexture = T.out; s.outputTexture = q; s.encode(commandBuffer: c); if !direct { let b = c.makeBlitCommandEncoder()!; b.copy(from: q, to: target); b.endEncoding() } } else { full("finish", target, [T.hdr, T.soft, T.wide, T.far]) }
        present(c); c.commit(); if wait { c.waitUntilCompleted(); gpuMS = (c.gpuEndTime - c.gpuStartTime) * 1000 }
    }
    /// For tests: a picture without a window.
    func picture(_ f: Frame, _ w: Int, _ h: Int) -> CGImage {        // a bare one has a clear background
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared; let t = device.makeTexture(descriptor: d)!; draw(f, into: t, wait: true); var b = [UInt8](repeating: 0, count: w * h * 4); t.getBytes(&b, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: (f.bare ? CGImageAlphaInfo.premultipliedFirst : .noneSkipFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: CGDataProvider(data: Data(b) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}
