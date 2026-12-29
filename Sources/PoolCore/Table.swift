import Foundation
import simd

/// A nine-foot table, in metres. x runs along it, z across it, and the cloth is at height 0.
public enum Table {
    public static let R = 0.028575, halfL = 1.27, halfW = 0.635
    public static let head = -halfL / 2, foot = halfL / 2          // the break is played from the head end towards +x
    static let cornerMouth = 0.124, sideMouth = 0.134
    public struct Pocket { public let c: V2, r: Double, mouth: V2, inward: V2, side: Bool }
    /// Corners are 0, 2, 3, 5. Sides are 1 and 4.
    public static let pockets: [Pocket] = {
        var a: [Pocket] = []
        for sz in [-1.0, 1.0] { for sx in [-1.0, 0, 1] {
            if sx == 0 { a.append(Pocket(c: V2(0, sz * (halfW + 0.062)), r: 0.061, mouth: V2(0, sz * halfW), inward: V2(0, -sz), side: true)) }
            else { let c = cornerMouth / 2.squareRoot(); a.append(Pocket(c: V2(sx * (halfL + 0.0255), sz * (halfW + 0.0255)), r: 0.062, mouth: V2(sx * (halfL - c / 2), sz * (halfW - c / 2)), inward: V2(-sx, -sz) / 2.squareRoot(), side: false)) }
        } }
        return a
    }()
    /// Each cushion is a nose with a slanted facing at both ends.
    public struct Cushion { public let a0: V2, a: V2, b: V2, b0: V2, out: V2 }
    public static let cushions: [Cushion] = {
        let c = cornerMouth / 2.squareRoot(), s = sideMouth / 2, deep = 0.05
        func corner(_ d: V2, _ o: V2) -> V2 { d * deep / tan(38 * .pi / 180) + o * deep }
        func side(_ d: V2, _ o: V2) -> V2 { d * deep / tan(76 * .pi / 180) + o * deep }
        var l: [Cushion] = []
        for z in [-1.0, 1.0] { for x in [-1.0, 1.0] {
            let o = V2(0, z), d = V2(x, 0), a = V2(x * s, z * halfW), b = V2(x * (halfL - c), z * halfW)
            l.append(Cushion(a0: a + side(-d, o), a: a, b: b, b0: b + corner(d, o), out: o)) } }
        for x in [-1.0, 1.0] { let o = V2(x, 0), a = V2(x * halfL, -halfW + c), b = V2(x * halfL, halfW - c); l.append(Cushion(a0: a + corner(V2(0, -1), o), a: a, b: b, b0: b + corner(V2(0, 1), o), out: o)) }
        return l
    }()
    static let walls: [(a: V2, b: V2)] = cushions.flatMap { [($0.a, $0.b), ($0.a0, $0.a), ($0.b, $0.b0)] }
    public static func inside(_ p: V2) -> Bool { abs(p.x) <= halfL - R && abs(p.y) <= halfW - R }
}
