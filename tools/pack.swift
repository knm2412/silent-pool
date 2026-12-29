// Packs a photographed room (.hdr, 8192 x 4096) for the game: a 6144 x 3072 picture that keeps its brightness in a curve,
// and a small exact copy for lighting. swiftc -O tools/pack.swift -o pack && ./pack in.hdr name outfolder
import Foundation
import ImageIO
import CoreGraphics
let a = CommandLine.arguments, d = [UInt8](try! Data(contentsOf: URL(fileURLWithPath: a[1]))); var i = 0
func line() -> String { var s = [UInt8](); while d[i] != 10 { s.append(d[i]); i += 1 }; i += 1; return String(decoding: s, as: UTF8.self) }
while line() != "" {}; let dim = line().split(separator: " "), H = Int(dim[1])!, W = Int(dim[3])!; precondition(W == 8192 && H == 4096)
var starts = [Int](); for _ in 0..<H { starts.append(i); precondition(d[i] == 2 && d[i + 1] == 2); i += 4; for _ in 0..<4 { var x = 0; while x < W { let n = Int(d[i]); if n > 128 { i += 2; x += n - 128 } else { i += 1 + n; x += n } } } }
var px = [Float](repeating: 0, count: W * H * 3)
px.withUnsafeMutableBufferPointer { p in d.withUnsafeBufferPointer { d in let p = UncheckedSendable(p.baseAddress!), d = UncheckedSendable(d.baseAddress!); DispatchQueue.concurrentPerform(iterations: H) { y in var i = starts[y] + 4, r = [UInt8](repeating: 0, count: W * 4); for c in 0..<4 { var x = 0; while x < W { var n = Int(d.v[i]); i += 1; if n > 128 { n -= 128; for _ in 0..<n { r[c * W + x] = d.v[i]; x += 1 }; i += 1 } else { for _ in 0..<n { r[c * W + x] = d.v[i]; i += 1; x += 1 } } } }; for x in 0..<W { let e = r[3 * W + x], f = e == 0 ? 0 : ldexpf(1, Int32(e) - 136); for c in 0..<3 { p.v[(y * W + x) * 3 + c] = Float(r[c * W + x]) * f } } } } }
struct UncheckedSendable<T>: @unchecked Sendable { let v: T; init(_ v: T) { self.v = v } }
// The middle brightness becomes 0.18.
var l = [Float](); for y in stride(from: H / 4, to: H * 3 / 4, by: 16) { for x in stride(from: 0, to: W, by: 16) { let k = (y * W + x) * 3; l.append(px[k] * 0.3 + px[k + 1] * 0.6 + px[k + 2] * 0.1) } }; l.sort(); let gain = 0.18 / max(l[l.count / 2], 1e-5); print(a[2], "gain", gain, "brightest", l.last! * gain)
func area(_ w: Int, _ h: Int, _ f: (Int, Int, Float, Float, Float) -> Void) { let sx = Float(W) / Float(w), sy = Float(H) / Float(h); for y in 0..<h { let y0 = Float(y) * sy, y1 = y0 + sy; for x in 0..<w { let x0 = Float(x) * sx, x1 = x0 + sx; var c = (Float(0), Float(0), Float(0)), t: Float = 0; var j = Int(y0); while Float(j) < y1 - 1e-3 && j < H { let wy = min(Float(j + 1), y1) - max(Float(j), y0); var i = Int(x0); while Float(i) < x1 - 1e-3 && i < W { let w = wy * (min(Float(i + 1), x1) - max(Float(i), x0)), k = (j * W + i) * 3; c.0 += px[k] * w; c.1 += px[k + 1] * w; c.2 += px[k + 2] * w; t += w; i += 1 }; j += 1 }; f(x, y, c.0 / t * gain, c.1 / t * gain, c.2 / t * gain) } } }
let w = 6144, h = 3072; var out = [UInt8](repeating: 255, count: w * h * 4); func enc(_ v: Float) -> UInt8 { UInt8(min(pow(v / (1 + v), 1 / 2.2), 1) * 255 + 0.5) }
area(w, h) { x, y, r, g, b in let k = (y * w + x) * 4; out[k] = enc(r); out[k + 1] = enc(g); out[k + 2] = enc(b) }
let c = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!, dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(a[3])/\(a[2]).jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!; CGImageDestinationAddImage(dest, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary); CGImageDestinationFinalize(dest)
var small = [Float16](repeating: 1, count: 256 * 128 * 4); area(256, 128) { x, y, r, g, b in let k = (y * 256 + x) * 4; small[k] = Float16(min(r, 6e4)); small[k + 1] = Float16(min(g, 6e4)); small[k + 2] = Float16(min(b, 6e4)) }
try! small.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: "\(a[3])/\(a[2]).light"))
