import AppKit
import CoreText
import PoolCore
import ImageIO
import simd

/// A place to play: a photographed room, and a table to suit it.
struct Room { let name: String, art: String, cloth: F3, grain: String, wood: F3, trim: F3, lamp: F3, sky: Float, turn: Float, eye: Float, floor: Float, exposure: Float
    static let all = [
        Room(name: "The Saloon", art: "saloon", cloth: F3(0.020, 0.150, 0.075), grain: "rosewood", wood: F3(0.62, 0.55, 0.50), trim: F3(0.80, 0.60, 0.32), lamp: F3(1.12, 0.97, 0.76), sky: 0.75, turn: 0.17, eye: 1.5, floor: 0.25, exposure: 1.0),
        Room(name: "Billiard Hall", art: "hall", cloth: F3(0.018, 0.105, 0.225), grain: "walnut", wood: F3(0.42, 0.25, 0.15), trim: F3(0.72, 0.70, 0.66), lamp: F3(1.08, 1.0, 0.90), sky: 0.70, turn: 0.0, eye: 1.5, floor: 0.35, exposure: 0.95),
        Room(name: "Ocean Lounge", art: "lounge", cloth: F3(0.105, 0.115, 0.135), grain: "walnut", wood: F3(0.20, 0.13, 0.095), trim: F3(0.72, 0.62, 0.46), lamp: F3(1.05, 1.0, 0.94), sky: 0.60, turn: 0.0, eye: 1.4, floor: 0.35, exposure: 1.0),
        Room(name: "The Bar", art: "pub", cloth: F3(0.215, 0.016, 0.028), grain: "rosewood", wood: F3(0.42, 0.36, 0.34), trim: F3(0.80, 0.58, 0.28), lamp: F3(1.06, 0.98, 0.86), sky: 0.27, turn: 0.22, eye: 1.5, floor: 0.25, exposure: 1.0)]
}
let ballColors: [F3] = { let c = [F3(0.78, 0.42, 0.008), F3(0.006, 0.030, 0.26), F3(0.50, 0.008, 0.012), F3(0.070, 0.012, 0.165), F3(0.72, 0.125, 0.006), F3(0.004, 0.115, 0.045), F3(0.165, 0.010, 0.016)]; return [F3(0.86, 0.82, 0.72)] + c + [F3(0.012, 0.012, 0.014)] + c }()
/// The colours players can have, as they look on screen.
let tints: [F3] = [F3(1.0, 0.78, 0.16), F3(0.16, 0.70, 1.0), F3(1.0, 0.28, 0.26), F3(0.30, 0.88, 0.42), F3(1.0, 0.42, 0.82), F3(1.0, 0.54, 0.12), F3(0.64, 0.46, 1.0), F3(0.92, 0.95, 1.0)]
func linear(_ c: F3) -> F3 { F3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2)) }

/// Pictures made in code: noise, the numbers on the balls, and the walls of each room.
enum Paint {
    static func noise(_ n: Int = 256) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: n * n * 4); var r = RNG(7)
        for (c, cells) in [[4, 8, 16, 32, 64], [8, 16, 32, 64], [6, 12, 24, 48], [128, 256]].enumerated() {
            var sum = [Double](repeating: 0, count: n * n), g = 1.0
            for k in cells { let v = (0..<(k * k)).map { _ in r.next() }; for y in 0..<n { for x in 0..<n { let u = Double(x) / Double(n) * Double(k), w = Double(y) / Double(n) * Double(k), i = Int(u), j = Int(w), a = smooth(0, 1, u - Double(i)), b = smooth(0, 1, w - Double(j)), i2 = (i + 1) % k, j2 = (j + 1) % k; sum[y * n + x] += g * lerp(lerp(v[j * k + i], v[j * k + i2], a), lerp(v[j2 * k + i], v[j2 * k + i2], a), b) } }; g *= 0.55 }
            let lo = sum.min()!, hi = sum.max()!; for i in sum.indices { out[i * 4 + c] = UInt8(255 * (sum[i] - lo) / (hi - lo)) }
        }
        return out
    }
    static func draw(_ w: Int, _ h: Int, _ f: (CGContext) -> Void) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: w * h * 4); d.withUnsafeMutableBytes { b in let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; f(c) }; return d
    }
    static func font(_ s: CGFloat, _ names: [String] = ["AvenirNext-Heavy"]) -> CTFont { CTFontCreateWithName((names.first ?? "Helvetica-Bold") as CFString, s, nil) }
    static func text(_ c: CGContext, _ s: String, _ f: CTFont, at p: CGPoint, color: CGColor, stroke: CGFloat = 0) {
        var a: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): f, .init(kCTForegroundColorAttributeName as String): color]; if stroke > 0 { a[.init(kCTStrokeWidthAttributeName as String)] = stroke; a[.init(kCTStrokeColorAttributeName as String)] = color }
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: a)), b = CTLineGetBoundsWithOptions(l, .useOpticalBounds), g = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds); c.textPosition = CGPoint(x: p.x - b.width / 2, y: p.y - g.midY); CTLineDraw(l, c)
    }
    static func digits() -> [UInt8] { draw(2048, 2048) { c in c.scaleBy(x: 2, y: 2); let w = CGColor(gray: 1, alpha: 1); for n in 1...15 { let p = CGPoint(x: Double(n % 4) * 256 + 128, y: 1024 - Double(n / 4) * 256 - 128); text(c, "\(n)", font(n > 9 ? 158 : 196, ["HelveticaNeue-Bold"]), at: CGPoint(x: p.x, y: p.y + (n == 6 || n == 9 ? 14 : 0)), color: w); if n == 6 || n == 9 { c.setFillColor(w); c.fill(CGRect(x: p.x - 45, y: p.y - 88, width: 90, height: 14)) } } } }
    static func color(_ c: F3, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: a) }
    static func crown(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> CGPath { let p = CGMutablePath(); p.addLines(between: [(-1, -0.6), (-1.15, 0.45), (-0.5, -0.02), (0, 0.75), (0.5, -0.02), (1.15, 0.45), (1, -0.6)].map { CGPoint(x: x + $0.0 * s, y: y + $0.1 * s) }); p.closeSubpath(); return p }
    /// Files that ship with the game, next to the shaders.
    static func file(_ n: String) -> URL { let a = Bundle.main.resourceURL?.appendingPathComponent("art/\(n)"); if let a, FileManager.default.fileExists(atPath: a.path) { return a }; return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/art/\(n)") }
    static func picture(_ n: String) -> (px: [UInt8], w: Int, h: Int) {
        guard let s = CGImageSourceCreateWithURL(file(n) as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return ([128, 128, 128, 255], 1, 1) }; let w = i.width, h = i.height; var d = [UInt8](repeating: 0, count: w * h * 4)
        d.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: i.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }; return (d, w, h)
    }
    /// A picture of brightness alone.
    static func gray(_ n: String) -> (px: [UInt8], w: Int, h: Int) {
        guard let s = CGImageSourceCreateWithURL(file(n) as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return ([128], 1, 1) }; let w = i.width, h = i.height; var d = [UInt8](repeating: 0, count: w * h)
        d.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: i.colorSpace ?? CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }; return (d, w, h)
    }
    /// The light a room gives to a matt surface facing any way, in nine numbers per colour.
    static func light(_ n: String) -> [F4] {
        guard let d = try? Data(contentsOf: file(n)), d.count == 256 * 128 * 8 else { return [F4(0.2, 0.2, 0.2, 0)] + [F4](repeating: F4(), count: 8) }; let px = d.withUnsafeBytes { Array($0.bindMemory(to: Float16.self)) }; var c = [F3](repeating: F3(), count: 9)
        for y in 0..<128 { let t = (Float(y) + 0.5) / 128 * .pi, area = sin(t) * (.pi / 128) * (2 * .pi / 256); for x in 0..<256 { let a = (Float(x) + 0.5) / 256 * 2 * .pi, v = F3(sin(t) * cos(a), cos(t), sin(t) * sin(a)), k = (y * 256 + x) * 4, l = simd_min(F3(Float(px[k]), Float(px[k + 1]), Float(px[k + 2])), F3(repeating: 12)) * area; for (i, b) in [0.282095, 0.488603 * v.y, 0.488603 * v.z, 0.488603 * v.x, 1.092548 * v.x * v.y, 1.092548 * v.y * v.z, 0.315392 * (3 * v.z * v.z - 1), 1.092548 * v.x * v.z, 0.546274 * (v.x * v.x - v.y * v.y)].enumerated() { c[i] += l * Float(b) } } }
        let k: [Float] = [0.282095, 0.488603 * 2 / 3, 0.488603 * 2 / 3, 0.488603 * 2 / 3, 1.092548 / 4, 1.092548 / 4, 0.315392 / 4, 1.092548 / 4, 0.546274 / 4]; return c.enumerated().map { F4($1 * k[$0], 0) }
    }
}
