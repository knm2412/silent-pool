import Foundation
import simd

public typealias V2 = SIMD2<Double>
public typealias V3 = SIMD3<Double>
public func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { min(max(v, a), b) }
public func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
public func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t) }
public func way(_ angle: Double) -> V2 { V2(cos(angle), sin(angle)) }

public struct RNG {
    var s: UInt64
    public init(_ seed: Int) { s = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 | 1; _ = next(); _ = next() }
    public mutating func next() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double((s &* 0x2545F4914F6CDD1D) >> 11) / Double(1 << 53) }
    public mutating func next(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
    public mutating func shuffle<T>(_ a: inout [T]) { for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, Int(next() * Double(i + 1))) } }
}
