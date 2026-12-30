import simd
import PoolCore

struct Vert { var p: (Float, Float, Float), n: (Float, Float, Float), uv: (Float, Float), c: (Float, Float, Float), mat: Float }
/// What a surface is made of. The numbers are the ones in the shader.
enum Mat: Float { case any = 0, cloth, cushion, frame, metal, pocket, floor, wall, glow, ball, varnish, soft, line = 12, post, spark, shirt, skin, hair, eye, cue }

struct Mesh {
    var v: [Vert] = [], mat = Mat.any, color = F3(1, 1, 1)
    mutating func add(_ p: F3, _ n: F3, _ uv: F2 = F2()) { v.append(Vert(p: (p.x, p.y, p.z), n: (n.x, n.y, n.z), uv: (uv.x, uv.y), c: (color.x, color.y, color.z), mat: mat.rawValue)) }
    mutating func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3, _ n: F3? = nil) { let m = n ?? normalize(cross(b - a, d - a)); for (p, t) in [(a, F2(0, 0)), (b, F2(1, 0)), (c, F2(1, 1)), (a, F2(0, 0)), (c, F2(1, 1)), (d, F2(0, 1))] { add(p, m, t) } }
    /// Faces outward from `o`.
    mutating func face(_ a: F3, _ b: F3, _ c: F3, _ d: F3, from o: F3) { let n = normalize(cross(b - a, d - a)); quad(a, b, c, d, dot(n, (a + c) / 2 - o) < 0 ? -n : n) }
    mutating func box(_ lo: F3, _ hi: F3) {
        let o = (lo + hi) / 2; func q(_ a: F3, _ b: F3, _ c: F3, _ d: F3) { face(a, b, c, d, from: o) }; let (a, b) = (lo, hi)
        q(F3(a.x, b.y, a.z), F3(b.x, b.y, a.z), F3(b.x, b.y, b.z), F3(a.x, b.y, b.z)); q(F3(a.x, a.y, a.z), F3(b.x, a.y, a.z), F3(b.x, a.y, b.z), F3(a.x, a.y, b.z)); q(F3(a.x, a.y, b.z), F3(b.x, a.y, b.z), b, F3(a.x, b.y, b.z)); q(a, F3(b.x, a.y, a.z), F3(b.x, b.y, a.z), F3(a.x, b.y, a.z)); q(F3(b.x, a.y, a.z), F3(b.x, a.y, b.z), b, F3(b.x, b.y, a.z)); q(a, F3(a.x, a.y, b.z), F3(a.x, b.y, b.z), F3(a.x, b.y, a.z))
    }
    /// Turned on a lathe round y: pairs of radius and height.
    mutating func lathe(_ l: [(Float, Float)], at o: F3 = F3(), _ n: Int = 28, inside: Bool = false, colors: [F3]? = nil) {
        for k in 0..<(l.count - 1) { if let c = colors { color = c[k] }; let (a, b) = (l[k], l[k + 1]), e = normalize(F2(b.1 - a.1, a.0 - b.0) + F2(1e-7, 0)) * (inside ? -1 : 1); for i in 0..<n { let s = Float(i) / Float(n) * 2 * .pi, t = Float(i + 1) / Float(n) * 2 * .pi; func p(_ q: (Float, Float), _ w: Float) -> F3 { o + F3(cos(w) * q.0, q.1, sin(w) * q.0) }; func m(_ w: Float) -> F3 { F3(cos(w) * e.x, e.y, sin(w) * e.x) }; for (q, w) in [(a, s), (b, s), (b, t), (a, s), (b, t), (a, t)] { add(p(q, w), m(w)) } } }
    }
    static func sphere(_ n: Int = 28, stretch: Float = 0) -> Mesh {       // stretched, it is a capsule from y 0 to 1 with radius 1 at both ends
        var m = Mesh(); func p(_ i: Int, _ j: Int) -> (F3, F3) { let a = Float(i) / Float(2 * n) * 2 * .pi, b = Float(j) / Float(n) * .pi, q = F3(sin(b) * cos(a), cos(b), sin(b) * sin(a)); return (q, q) }
        for j in 0..<n { for i in 0..<(2 * n) { let q = [p(i, j), p(i, j + 1), p(i + 1, j + 1), p(i + 1, j)]; for k in [0, 1, 2, 0, 2, 3] { m.add(q[k].0, q[k].1) } } }; return m
    }
    static func tube() -> Mesh { var m = Mesh(); m.lathe([(0, 0), (1, 0), (1, 1), (0, 1)], 24); return m }
    static func cube() -> Mesh { var m = Mesh(); m.box(F3(-0.5, -0.5, -0.5), F3(0.5, 0.5, 0.5)); return m }
    static func bell() -> Mesh { var m = Mesh(); let l: [(Float, Float)] = [(0.009, 0), (0.0095, 0.025), (0.012, 0.050), (0.018, 0.075), (0.030, 0.098), (0.044, 0.112), (0.046, 0.113), (0.044, 0.1115), (0.029, 0.096), (0.016, 0.073), (0.004, 0.040)]; m.lathe(l, 32); return m }
    static func cup() -> Mesh { var m = Mesh(); m.lathe([(0, 0), (0.030, 0), (0.031, 0.004), (0.0365, 0.055), (0.0375, 0.057), (0.0435, 0.112)], 36); m.color = F3(1, 1, 1); m.mat = .soft; m.lathe([(0.0435, 0.112), (0.0452, 0.1135), (0.0452, 0.116), (0.0430, 0.116), (0.0415, 0.112), (0.0395, 0.090)], 36); return m }
    static func disc() -> Mesh { var m = Mesh(); m.quad(F3(-1, 0, -1), F3(1, 0, -1), F3(1, 0, 1), F3(-1, 0, 1), F3(0, 1, 0)); return m }

    /// A surface stretched over rows of points, each with the way it faces.
    mutating func skin(_ rows: [[(F3, F3)]], _ uv: ((Int, Int) -> F2)? = nil) { for i in 0..<(rows.count - 1) { for j in 0..<(rows[i].count - 1) { for (a, b) in [(0, 0), (1, 0), (1, 1), (0, 0), (1, 1), (0, 1)] { let q = rows[i + a][j + b]; add(q.0, normalize(q.1), uv?(i + a, j + b) ?? F2()) } } } }
    /// The way a cross-section faces at each point: smooth, but keeping sharp corners sharp. Gives pairs of points for every piece.
    static func facing(_ l: [(Float, Float)]) -> [((Float, Float), F2, (Float, Float), F2)] {
        let n = (0..<(l.count - 1)).map { normalize(F2(-(l[$0 + 1].1 - l[$0].1), l[$0 + 1].0 - l[$0].0)) }; return n.indices.map { k in let a = k > 0 && dot(n[k], n[k - 1]) > 0.55 ? normalize(n[k] + n[k - 1]) : n[k], b = k + 1 < n.count && dot(n[k], n[k + 1]) > 0.55 ? normalize(n[k] + n[k + 1]) : n[k]; return (l[k], a, l[k + 1], b) }
    }
    /// The table, all but the balls.
    static func table() -> Mesh {
        var m = Mesh(); let L = Float(Table.halfL), W = Float(Table.halfW), up = F3(0, 1, 0)
        m.mat = .cloth; let l = L + 0.09, w = W + 0.09; m.quad(F3(-l, 0, -w), F3(l, 0, -w), F3(l, 0, w), F3(-l, 0, w), up)
        // Cushions, rounded like the real rubber under its cloth.
        let rubber = Mesh.facing([(0.017, 0), (0.0105, 0.012), (0.0035, 0.029), (0.0004, 0.0345), (0, 0.0365), (0.0010, 0.0390), (0.0036, 0.0415), (0.0085, 0.0435), (0.018, 0.0452), (0.034, 0.0466), (0.0525, 0.0472)])
        for c in Table.cushions {
            m.mat = .cushion; let o = F3(Float(c.out.x), 0, Float(c.out.y)); func at(_ p: V2, _ q: V2, _ t: Float, _ y: Float) -> F3 { let r = p + (q - p) * Double(t / 0.05); return F3(Float(r.x), y, Float(r.y)) }
            for (p, n, q, k) in rubber { m.skin([[(at(c.a, c.a0, p.0, p.1), o * n.x + up * n.y), (at(c.b, c.b0, p.0, p.1), o * n.x + up * n.y)], [(at(c.a, c.a0, q.0, q.1), o * k.x + up * k.y), (at(c.b, c.b0, q.0, q.1), o * k.x + up * k.y)]]) }
            let mid = at((c.a + c.b) / 2, (c.a + c.b) / 2, 0, 0); for (e, f) in [(c.a, c.a0), (c.b, c.b0)] { let d = f - e; var n = normalize(F3(Float(-d.y), 0, Float(d.x))); let z = at(e, f, 0.0525, 0); if dot(n, z - mid) < 0 { n = -n }; for (p, _, q, _) in rubber { for v in [at(e, f, p.0, p.1), at(e, f, q.0, q.1), z] { m.add(v, n) } } }
        }
        // The frame: one shape carried all the way round, with rounded corners outside and mitred ones inside.
        m.mat = .frame; func ring(_ t: Float, _ y: Float, _ n: F2) -> [(F3, F3)] {
            let r = 0.085 * smoothf(0.052, 0.17, t), x = L + t - r, z = W + t - r; var l: [(F3, F3)] = []
            for (k, s) in [F2(1, 1), F2(-1, 1), F2(-1, -1), F2(1, -1)].enumerated() { for i in 0...8 { let a = (Float(k) + Float(i) / 8) * .pi / 2, d = F3(cos(a), 0, sin(a)); l.append((F3(s.x * x, y, s.y * z) + d * r, d * n.x + up * n.y)) } }; l.append(l[0]); return l }
        for (p, n, q, k) in Mesh.facing([(0.050, 0.038), (0.050, 0.0475), (0.0522, 0.0503), (0.0575, 0.0515), (0.158, 0.0515), (0.168, 0.0505), (0.1765, 0.0470), (0.1815, 0.0405), (0.1830, 0.0320), (0.1830, -0.012), (0.1800, -0.0185), (0.1745, -0.022), (0.1745, -0.112), (0.1700, -0.122), (0.1580, -0.128), (0.1480, -0.128), (0.1480, -0.235), (0.05, -0.235)]) { m.skin([ring(p.0, p.1, n), ring(q.0, q.1, k)]) }
        m.mat = .metal; m.color = F3(0.72, 0.56, 0.30); for (p, n, q, k) in Mesh.facing([(0.1744, -0.0245), (0.1775, -0.0255), (0.1775, -0.0285), (0.1744, -0.0295)]) { m.skin([ring(p.0, p.1, n), ring(q.0, q.1, k)]) }
        // Leather pockets, with a padded lip.
        m.mat = .pocket; m.color = F3(1, 1, 1); for p in Table.pockets { let c = F3(Float(p.c.x), 0, Float(p.c.y)), r = Float(p.r); func hoop(_ q: (Float, Float), _ n: F2) -> [(F3, F3)] { (0...48).map { let a = Float($0) / 48 * 2 * .pi, d = F3(cos(a), 0, sin(a)); return (c + d * q.0 + up * q.1, d * n.x + up * n.y) } }
            var along: Float = 0; for (a, n, b, k) in Mesh.facing([(0.012, -0.115), (r * 0.7, -0.112), (r * 0.93, -0.095), (r + 0.0006, -0.06), (r + 0.0006, 0.040), (r + 0.0010, 0.0490), (r + 0.0035, 0.0545), (r + 0.0085, 0.0570), (r + 0.0140, 0.0560), (r + 0.0180, 0.0510)]) { let long = hypot(b.0 - a.0, b.1 - a.1), s = along; along += long; m.skin([hoop(a, n), hoop(b, k)]) { i, j in F2(Float(j) / 48 * 1.6, (s + Float(i) * long) * 3.6) } } }
        m.mat = .varnish; m.color = F3(0.055, 0.026, 0.014); for x in [-L * 0.80, L * 0.80] { for z in [-W * 0.72, W * 0.72] { m.lathe([(0.0, -0.80), (0.060, -0.80), (0.066, -0.785), (0.058, -0.765), (0.045, -0.75), (0.052, -0.70), (0.072, -0.60), (0.088, -0.50), (0.092, -0.43), (0.080, -0.37), (0.062, -0.345), (0.070, -0.325), (0.098, -0.315), (0.105, -0.295), (0.105, -0.23)], at: F3(x, 0, z), 32) } }
        return m
    }
    /// The tip is at 0 and the butt towards +y. The shader paints it, in the style that was picked.
    static func cue() -> Mesh {
        var m = Mesh(); m.lathe([(0, 0), (0.0040, 0.0006), (0.0056, 0.002), (0.0062, 0.010), (0.0065, 0.032), (0.0078, 0.36), (0.0102, 0.72), (0.0106, 0.735), (0.0118, 0.90), (0.0128, 0.94), (0.0140, 1.12), (0.0150, 1.34), (0.0152, 1.40), (0.0152, 1.43), (0.0140, 1.446), (0, 1.452)], 24); return m
    }
}
