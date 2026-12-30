import Foundation
import simd

/// Looks for a shot the way a person does: ghost ball, pocket, power. Then it tries the best ones out in its head.
public enum Bot {
    public static let names = ["Rookie", "Easy", "Medium", "Hard", "Pro"]
    static func clear(_ a: V2, _ b: V2, _ m: Match, but: [Int]) -> Bool {
        let e = b - a, l = simd_length_squared(e); guard l > 1e-9 else { return true }
        func near(_ p: V2) -> Double { let u = clamp(simd_dot(p - a, e) / l, 0, 1); return simd_distance(p, a + e * u) }
        for i in 1..<16 where m.balls[i].state == .on && !but.contains(i) { if near(m.balls[i].p) < 2 * Table.R - 0.001 { return false } }; return !m.posts.contains { near($0) < Table.R + Sim.postR }
    }
    /// How good a result is for whoever played it.
    static func worth(_ s: Shot, _ m: Match) -> Double {
        var sim = Sim(m.balls, posts: m.posts); sim.strike(s); let o = sim.finish(); var n = m; let me = m.turn, side = m.side(me); _ = n.apply(o); var v = 0.0
        if m.setup.mode == .golf { v = Double(o.potted.filter { $0 > 0 }.count) * 10 - (o.scratch ? 12 : 0); if n.next != .play { return v + 20 } }
        else { if n.next != .play { return n.wins[side] > m.wins[side] ? 100 : -100 }; if n.turn == me { v += 12 + Double(o.potted.count) } else { v -= n.hand == .anywhere ? 14 : 0 } }
        // An easy next ball is worth something, and so is leaving the others nothing.
        if o.on[0], n.hand == .no { let k = options(n, from: n.balls[0].p).first?.ease ?? 0; v += (n.turn == me ? 4 : -4) * k }; return v
    }
    static func options(_ m: Match, from p: V2) -> [(angle: Double, ease: Double, far: Double)] {
        var l: [(angle: Double, ease: Double, far: Double)] = []; let R = Table.R
        for t in m.targets { let b = m.balls[t].p; for k in Table.pockets {
            // Aim at the part of the mouth that is really open from here.
            let goal = k.side ? k.mouth : k.mouth - k.inward * 0.02, d = simd_normalize(goal - b), open = simd_dot(d, -k.inward); if open < (k.side ? 0.5 : 0.2) { continue }
            let g = b - d * 2 * R; guard Table.inside(g) || simd_distance(b, goal) < 0.25 else { continue }; let c = g - p, L = simd_length(c); guard L > 0.004 else { continue }; let cut = simd_dot(c / L, d); if cut < 0.18 { continue }
            guard clear(p, g, m, but: [t]), clear(b, goal, m, but: [t]) else { continue }; let D = simd_distance(b, goal)
            l.append((atan2(c.y, c.x), cut * (0.4 + 0.6 * open) / (1 + 0.5 * D * L + 0.35 * D + 0.2 * L), D + L))
        } }
        return l.sorted { $0.ease > $1.ease }
    }
    /// The best shot it can find. `level` 0 to 4 says how straight it shoots and how long it thinks.
    public static func shot(_ m: Match, level: Int, seed: Int) -> Shot {
        var r = RNG(seed), cue = m.balls[0].p; let golf = m.setup.mode == .golf
        if m.opening { cue = m.nearest(V2(Table.head, r.next(-0.25, 0.25))); let a = m.balls.enumerated().filter { $0.offset > 0 && $0.element.state == .on }.min { $0.element.p.x < $1.element.p.x }!.element.p; let d = a - cue; return Shot(angle: atan2(d.y, d.x) + r.next(-0.004, 0.004), speed: [6.4, 7.4, 8.4, 8.9, 9.3][level] * r.next(0.95, 1), cue: cue) }
        if m.hand != .no {       // find the easiest place to shoot from
            var best = -1.0; for t in m.targets { for k in Table.pockets { let b = m.balls[t].p, d = simd_normalize(k.mouth - b); for back in [0.18, 0.32] { for lean in [-0.35, 0.0, 0.35] { let c = cos(lean), s = sin(lean), q = b - V2(d.x * c - d.y * s, d.x * s + d.y * c) * back; if m.free(q), let e = options(m, from: q).first?.ease, e > best { best = e; cue = q } } } } }; cue = m.nearest(cue)
        }
        var best: (Shot, Double)?; func attempt(_ s: Shot) { let v = worth(s, m); if v > best?.1 ?? -1e9 { best = (s, v) } }
        let found = options(m, from: cue)
        for o in found.prefix([1, 2, 4, 5, 6][level]) { let need = min((2 * 0.105 * 9.81 * 0.1 * (o.far + 0.6)).squareRoot() * 1.7 / max(o.ease * 1.6, 0.45), 5)
            for k in [1.0, 1.6] { for t in level < 2 ? [0.0] : [-0.35, 0.0, 0.35] { for a in [-0.012, -0.005, 0, 0.005, 0.012] { attempt(Shot(angle: o.angle + a, speed: min(need * k, 8), side: 0, top: t, cue: cue)) } } } }
        if best == nil || best!.1 < (golf ? 9 : 10) {     // nothing simple: try all round, which finds combinations, banks and safe shots
            let n = [20, 40, 90, 120, 150][level]; for _ in 0..<n { attempt(Shot(angle: r.next(0, 2 * .pi), speed: Shot.speed(r.next(0.3, 0.85)), cue: cue)) }
            for t in m.targets { let d = m.balls[t].p - cue; for k in [-0.02, 0, 0.02] { for v in [1.2, 2.4, 4.5] { attempt(Shot(angle: atan2(d.y, d.x) + k, speed: v, cue: cue)) } } }
        }
        var s = best!.0; let off = [0.034, 0.016, 0.0072, 0.0034, 0.0012][level]; s.angle += (r.next(-1, 1) + r.next(-1, 1)) * off; s.speed = min(s.speed * (1 + r.next(-1, 1) * [0.20, 0.12, 0.06, 0.04, 0.02][level]), Shot.fastest); return s
    }
}
