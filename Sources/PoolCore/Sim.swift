import Foundation
import simd

public struct Ball: Codable, Equatable, Sendable {
    public enum State: Int, Codable, Sendable { case on, falling, down }
    public var p: V2, v = V2(), w = V3(), state = State.on, y = 0.0, pocket = -1
    public init(_ p: V2, _ s: State = .on) { self.p = p; state = s }
    var moving: Bool { v != V2() || w != V3() }
}
/// What the player does. `side` and `top` are where the tip meets the ball, in ball radii.
public struct Shot: Codable, Equatable, Sendable {
    public var angle: Double, speed: Double, side: Double, top: Double, cue: V2
    public init(angle: Double, speed: Double, side: Double = 0, top: Double = 0, cue: V2) { self.angle = angle; self.speed = speed; self.side = side; self.top = top; self.cue = cue }
    public static let fastest = 9.5, edge = 0.5
    public static func speed(_ power: Double) -> Double { 0.25 + (fastest - 0.25) * pow(clamp(power, 0, 1), 1.8) }
    public var sane: Bool { angle.isFinite && speed.isFinite && speed >= 0 && speed <= Self.fastest + 0.01 && side.isFinite && top.isFinite && hypot(side, top) < Self.edge + 0.02 && cue.x.isFinite && cue.y.isFinite && abs(cue.x) < Table.halfL + 0.06 && abs(cue.y) < Table.halfW + 0.06 }
}
/// What came of a shot. The rules look at nothing else, so every Mac agrees.
public struct Outcome: Codable, Equatable, Sendable {
    public var first: Int?, potted: [Int] = [], pockets: [Int] = [], rail = false, banks = 0, at: [V2] = [], on: [Bool] = [], time = 0.0
    public init() {}
    public var scratch: Bool { potted.contains(0) }
    public var sane: Bool { at.count == 16 && on.count == 16 && potted.count <= 16 && pockets.count == potted.count && potted.allSatisfy { (0..<16).contains($0) } && pockets.allSatisfy { (0..<6).contains($0) } && first.map { (1..<16).contains($0) } ?? true && time.isFinite && zip(at, on).allSatisfy { !$1 || ($0.x.isFinite && $0.y.isFinite && abs($0.x) < 1.4 && abs($0.y) < 0.8) } }
}

/// Rigid balls on cloth: sliding, rolling, spin, throw and cushions. The steps depend only on the balls, never on the frame rate.
public struct Sim: Sendable {
    public enum Event: Sendable { case click(Double, V2), rail(Double, V2), post(Double, Int), pot(Int, Int, Double) }
    public var balls: [Ball], posts: [V2], t = 0.0, events: [Event] = [], outcome = Outcome()
    public static let postR = 0.030
    static let g = 9.81, slide = 0.20, roll = 0.0105, twist = 11.0, R = Table.R
    public init(_ b: [Ball], posts: [V2] = []) { balls = b; self.posts = posts }
    public var still: Bool { !balls.contains { $0.state == .falling || ($0.state == .on && $0.moving) } }

    public mutating func strike(_ s: Shot) {
        let d = way(s.angle), k = 2.5 * s.speed / Self.R; balls[0].p = s.cue; balls[0].state = .on; balls[0].v = d * s.speed
        balls[0].w = V3(d.y * k * s.top, k * s.side, -d.x * k * s.top); t = 0; outcome = Outcome(); events = []
    }
    /// Plays the whole shot at once.
    public mutating func finish() -> Outcome { while !still && t < 40 { step() }; return seal() }
    public mutating func seal() -> Outcome { for i in balls.indices { balls[i].v = V2(); balls[i].w = V3(); if balls[i].state == .falling { balls[i].state = .down } }; outcome.at = balls.map(\.p); outcome.on = balls.map { $0.state == .on }; outcome.time = t; return outcome }

    public mutating func step() {
        var top = 0.0; for b in balls where b.state == .on { top = max(top, simd_length_squared(b.v)) }
        let dt = min(0.004, 0.0025 / max(top.squareRoot(), 0.01)); t += dt; let R = Self.R
        for i in balls.indices {
            if balls[i].state == .falling { fall(i, dt); continue }; guard balls[i].state == .on, balls[i].moving else { continue }
            drive(&balls[i], dt)
        }
        var touching: [(Int, Int)] = []; let near = 4 * R * R
        balls.withUnsafeBufferPointer { b in for i in 0..<b.count where b[i].state == .on { let still = !b[i].moving, p = b[i].p; for j in (i + 1)..<max(b.count, i + 1) where b[j].state == .on { if simd_distance_squared(b[j].p, p) < near * 1.02, !(still && !b[j].moving) || top > 1 { touching.append((i, j)) } } } }
        for sweep in 0..<6 where !touching.isEmpty {
            var hit = false
            for (i, j) in touching { do {
                var d = balls[j].p - balls[i].p; let q = simd_length_squared(d); if q >= near { continue }; if !balls[i].moving && !balls[j].moving { continue }
                let rel = balls[i].v - balls[j].v
                if simd_dot(rel, d) > 1e-9 {
                    // Go back to the moment they touched, so the angle is exact however fast it was.
                    let a = simd_length_squared(rel), b = -simd_dot(rel, d), c = q - 4 * R * R; var s = 0.0
                    if sweep == 0, a > 1e-9 { let k = b * b - a * c; if k > 0 { s = clamp((b + k.squareRoot()) / a, 0, dt) } }
                    balls[i].p -= balls[i].v * s; balls[j].p -= balls[j].v * s; d = balls[j].p - balls[i].p; collide(i, j, simd_normalize(d)); balls[i].p += balls[i].v * s; balls[j].p += balls[j].v * s; hit = true
                }
                d = balls[j].p - balls[i].p; let l = simd_length(d), over = 2 * R - l; if over > 0 { let n = l > 1e-9 ? d / l : V2(1, 0); balls[i].p -= n * (over / 2 + 1e-7); balls[j].p += n * (over / 2 + 1e-7) }
            } }
            if !hit { break }
        }
        for i in balls.indices where balls[i].state == .on && balls[i].moving {
            for (k, q) in posts.enumerated() { let d = balls[i].p - q, l = simd_length(d); if l < R + Self.postR { let n = d / max(l, 1e-9), v = -simd_dot(balls[i].v, n); balls[i].p = q + n * (R + Self.postR); if v > 0 { bounce(i, n, 0.92); events.append(.post(v, k)); touched(i) } } }
            let p = balls[i].p; guard abs(p.x) > Table.halfL - R || abs(p.y) > Table.halfW - R else { continue }
            if let k = Table.pockets.firstIndex(where: { simd_length_squared($0.c - p) < $0.r * $0.r }) { pot(i, k); continue }
            for w in Table.walls {
                let e = w.b - w.a, u = clamp(simd_dot(balls[i].p - w.a, e) / simd_length_squared(e), 0, 1), d = balls[i].p - (w.a + e * u), l = simd_length(d); if l >= R || l < 1e-9 { continue }
                let n = d / l, v = -simd_dot(balls[i].v, n); balls[i].p += n * (R - l); if v > 0 { if v > 0.02 { events.append(.rail(v, balls[i].p)) }; bounce(i, n, clamp(0.90 - 0.022 * v, 0.62, 0.9)); touched(i) }
            }
            let o = balls[i].p; if abs(o.x) > Table.halfL + 0.05 || abs(o.y) > Table.halfW + 0.05 { pot(i, Table.pockets.indices.min { simd_distance(Table.pockets[$0].c, o) < simd_distance(Table.pockets[$1].c, o) }!) }
        }
    }
    private mutating func touched(_ i: Int) { if outcome.first != nil { outcome.rail = true } else if i == 0 { outcome.banks += 1 } }
    private mutating func pot(_ i: Int, _ k: Int) { balls[i].state = .falling; balls[i].pocket = k; balls[i].y = 0; balls[i].w.y = 0; outcome.potted.append(i); outcome.pockets.append(k); events.append(.pot(i, k, simd_length(balls[i].v))) }
    private func drive(_ b: inout Ball, _ dt: Double) {
        let R = Self.R, u = b.v + R * V2(b.w.z, -b.w.x), s = simd_length(u), most = 3.5 * Self.slide * Self.g * dt
        if s > most { let a = u / s * (-Self.slide * Self.g); b.v += a * dt; b.w.x -= 2.5 / R * a.y * dt; b.w.z += 2.5 / R * a.x * dt }
        else { b.v -= u * (2.0 / 7); let l = simd_length(b.v), less = Self.roll * Self.g * dt; b.v = l > less ? b.v * ((l - less) / l) : V2(); b.w.x = b.v.y / R; b.w.z = -b.v.x / R }
        let q = Self.twist * dt; b.w.y = abs(b.w.y) > q ? b.w.y - (b.w.y > 0 ? q : -q) : 0; b.p += b.v * dt
    }
    private mutating func collide(_ i: Int, _ j: Int, _ n: V2) {
        let rel = balls[i].v - balls[j].v, vn = simd_dot(rel, n), J = 0.5 * (1 + 0.95) * vn, n3 = V3(n.x, 0, n.y)
        if outcome.first == nil { if i == 0 { outcome.first = j } }
        let s = V3(rel.x, 0, rel.y) - n3 * vn + simd_cross(balls[i].w + balls[j].w, n3) * Self.R, l = simd_length(s)
        balls[i].v -= n * J; balls[j].v += n * J
        if l > 1e-6 { let k = min((0.04 + 0.06 * exp(-1.1 * l)) * J, l / 7), f = s / l * k, q = simd_cross(n3, -f) * (2.5 / Self.R); balls[i].v -= V2(f.x, f.z); balls[j].v += V2(f.x, f.z); balls[i].w += q; balls[j].w += q }
        if vn > 0.01 { events.append(.click(vn, balls[i].p + n * Self.R)) }
    }
    /// `n` points from the cushion to the ball.
    private mutating func bounce(_ i: Int, _ n: V2, _ e: Double) {
        let vn = -simd_dot(balls[i].v, n), J = (1 + e) * vn, n3 = V3(n.x, 0, n.y), v3 = V3(balls[i].v.x, 0, balls[i].v.y)
        let s = v3 + n3 * vn + simd_cross(balls[i].w, -n3) * Self.R, l = simd_length(s); balls[i].v += n * J
        if l > 1e-6 { let f = -s / l * min(0.16 * J, l * 2 / 7); balls[i].v += V2(f.x, f.z); balls[i].w += simd_cross(-n3, f) * (2.5 / Self.R) }
    }
    private mutating func fall(_ i: Int, _ dt: Double) {
        let k = Table.pockets[balls[i].pocket], d = balls[i].p - k.c, l = simd_length(d), room = k.r - Self.R; balls[i].v *= exp(-3 * dt)
        balls[i].w.y -= Self.g * dt; balls[i].y += balls[i].w.y * dt; balls[i].p += balls[i].v * dt     // w.y holds the falling speed here
        if l > room && balls[i].y < -Self.R * 0.4 { let n = d / l; balls[i].p = k.c + n * max(room, l - 0.6 * dt); let v = simd_dot(balls[i].v, n); if v > 0 { balls[i].v -= n * v * 1.4 } } else if l > room { balls[i].v -= d / l * 2.5 * dt }
        if balls[i].y < -0.16 { balls[i].state = .down; balls[i].v = V2(); balls[i].w = V3() }
    }
}

/// Where the cue ball would go, for the aiming line.
public struct Aim { public var end: V2, ball: Int?, object = V2(), cue = V2(), thick = 0.0
    public static func look(_ balls: [Ball], posts: [V2] = [], from p: V2, angle: Double) -> Aim {
        let d = way(angle), R = Table.R; var best = 9.0, hit: Int?
        func circle(_ c: V2, _ r: Double) -> Double? { let m = c - p, b = simd_dot(m, d), k = b * b - simd_length_squared(m) + r * r; guard k > 0, b > 0 else { return nil }; let s = b - k.squareRoot(); return s > -0.001 ? max(s, 0) : nil }
        for (i, b) in balls.enumerated() where i > 0 && b.state == .on { if let s = circle(b.p, 2 * R), s < best { best = s; hit = i } }
        for q in posts { if let s = circle(q, R + Sim.postR), s < best { best = s; hit = nil } }
        for (c, v, h) in [(p.x, d.x, Table.halfL - R), (p.y, d.y, Table.halfW - R)] where abs(v) > 1e-9 { let s = ((v > 0 ? h : -h) - c) / v; if s < best { best = s; hit = nil } }
        var a = Aim(end: p + d * max(best, 0), ball: hit); if let h = hit { let n = simd_normalize(balls[h].p - a.end), k = simd_dot(d, n); a.object = n; a.thick = k; let t = d - n * k; a.cue = simd_length(t) > 1e-6 ? simd_normalize(t) : V2() }; return a
    }
}
