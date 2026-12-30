// Packs the detail of a photographed room (.hdr, 16384 x 8192): how bright things are, 12288 x 6144, on the same curve as
// tools/pack.swift. swiftc -O tools/fine.swift -o fine && ./fine in.hdr name outfolder
import Foundation
import ImageIO
import CoreGraphics
struct Un<T>: @unchecked Sendable { let v: T; init(_ v: T) { self.v = v } }
let a = CommandLine.arguments, data = try! Data(contentsOf: URL(fileURLWithPath: a[1]), options: .alwaysMapped), d = Un(data.withUnsafeBytes { $0.bindMemory(to: UInt8.self).baseAddress! }); var i = 0
func line() -> String { var s = [UInt8](); while d.v[i] != 10 { s.append(d.v[i]); i += 1 }; i += 1; return String(decoding: s, as: UTF8.self) }
while line() != "" {}; let dim = line().split(separator: " "), H = Int(dim[1])!, W = Int(dim[3])!; precondition(W == 16384 && H == 8192)
var starts = [Int](); for _ in 0..<H { starts.append(i); precondition(d.v[i] == 2 && d.v[i + 1] == 2); i += 4; for _ in 0..<4 { var x = 0; while x < W { let n = Int(d.v[i]); if n > 128 { i += 2; x += n - 128 } else { i += 1 + n; x += n } } } }
func row(_ y: Int, _ o: UnsafeMutablePointer<Float>) { var i = starts[y] + 4, r = [UInt8](repeating: 0, count: W * 4); for c in 0..<4 { var x = 0; while x < W { var n = Int(d.v[i]); i += 1; if n > 128 { n -= 128; for _ in 0..<n { r[c * W + x] = d.v[i]; x += 1 }; i += 1 } else { for _ in 0..<n { r[c * W + x] = d.v[i]; i += 1; x += 1 } } } }
    for x in 0..<W { let e = r[3 * W + x], f = e == 0 ? 0 : ldexpf(1, Int32(e) - 136); for c in 0..<3 { o[x * 3 + c] = Float(r[c * W + x]) * f } } }
var l = [Float](), one = [Float](repeating: 0, count: W * 3); for y in stride(from: H / 4, to: H * 3 / 4, by: 32) { row(y, &one); for x in stride(from: 0, to: W, by: 32) { l.append(one[x * 3] * 0.3 + one[x * 3 + 1] * 0.6 + one[x * 3 + 2] * 0.1) } }; l.sort(); let gain = 0.18 / max(l[l.count / 2], 1e-5); print(a[2], "gain", gain)
// Every 4 across become 3, and the same down.
let w = W * 3 / 4, h = H * 3 / 4; var out = [UInt8](repeating: 0, count: w * h); func enc(_ v: Float) -> Float { pow(v / (1 + v), 1 / 2.2) }
out.withUnsafeMutableBufferPointer { b in let b = Un(b.baseAddress!); DispatchQueue.concurrentPerform(iterations: H / 4) { g in var p = [[Float]](repeating: [Float](repeating: 0, count: W * 3), count: 4); for k in 0..<4 { row(g * 4 + k, &p[k]) }; let near: [(Int, Int, Float)] = [(0, 1, 0.75), (1, 2, 0.5), (2, 3, 0.25)]
    for (j, m) in near.enumerated() { for x in 0..<w { let q = x / 3 * 4, n = near[x % 3]; func at(_ c: Int) -> Float { let u = p[m.0][(q + n.0) * 3 + c] * n.2 + p[m.0][(q + n.1) * 3 + c] * (1 - n.2), v = p[m.1][(q + n.0) * 3 + c] * n.2 + p[m.1][(q + n.1) * 3 + c] * (1 - n.2); return (u * m.2 + v * (1 - m.2)) * gain }; b.v[(g * 3 + j) * w + x] = UInt8(min(enc(at(0)) * 0.30 + enc(at(1)) * 0.59 + enc(at(2)) * 0.11, 1) * 255 + 0.5) } } } }
let c = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!, dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(a[3])/\(a[2])_fine.jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!; CGImageDestinationAddImage(dest, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.80] as CFDictionary); print(CGImageDestinationFinalize(dest))
