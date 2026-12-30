import AppKit
import PoolCore
import simd
let args = CommandLine.arguments
func opt(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
func save(_ i: CGImage, _ path: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.88])!.write(to: URL(fileURLWithPath: path)) }
/// --look <folder>: pictures of the rooms, without opening a window.
func looks(_ folder: String) throws {
    let r = try Renderer(); r.renderScale = 1; try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true); var s = Setup(); s.mode = .eight; s.count = 1; let m = Match(s, [Player(id: 0, name: "a", color: 0)])
    for k in 0..<4 { var f = Frame(); f.room = k; f.balls = m.balls.enumerated().map { ($0, F3(Float($1.p.x), Float(Table.R), Float($1.p.y)), simd_quatf(angle: Float($0) * 0.4 + 0.2, axis: normalize(F3(1, 0.4 * Float($0 % 3), 0.3)))) }; if k % 2 == 0 { f.posts = [(V2(0, 0.2), 0), (V2(0, -0.2), 0)] }
        f.camera = Camera(eye: F3(-1.75, 0.45, 0.10), look: F3(0, 0, 0), fov: 48); save(r.picture(f, 1280, 800), "\(folder)/\(k)a.jpg"); f.camera = Camera(eye: F3(0.15, 0.22, 0.38), look: F3(0.72, 0.02, 0), fov: 40); f.focus = 0.7; save(r.picture(f, 1280, 800), "\(folder)/\(k)b.jpg"); f.focus = 4; f.camera = Camera(eye: F3(-2.9, 1.2, 2.2), look: F3(0.2, -0.1, -0.3), fov: 55); save(r.picture(f, 1280, 800), "\(folder)/\(k)c.jpg"); print(k, r.gpuMS) }
}
if let f = opt("--look") { do { try looks(f) } catch { print(error); exit(1) }; exit(0) }

_ = NSApplication.shared
do { if let f = opt("--shots") { try shots(f); exit(0) }; if let f = opt("--clips") { try clips(f); exit(0) }; if let f = opt("--art") { try art(f); exit(0) }; if let f = opt("--icon") { try icon(f); exit(0) }; if args.contains("--soak") { soak() }; if args.contains("--bench") { try bench(); exit(0) }; if args.contains("--hands") { hands() }; if args.contains("--idle") { idle() }; if args.contains("--pair") { pair() } } catch { print(error); exit(1) }
let app = NSApplication.shared, delegate = App(); app.setActivationPolicy(args.contains("--quiet") ? .accessory : .regular); app.delegate = delegate; app.run()
