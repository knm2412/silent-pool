import Foundation
import simd

/// One finger on the trackpad, in millimetres from the bottom-left corner.
public struct Finger { public var id: Int, pos: V2
    public init(id: Int, pos: V2) { self.id = id; self.pos = pos } }

/// Reads the hands. One finger pulls the cue back and pushes it through. Two fingers aim. Pressing and sliding moves the tip.
public final class Stroke {
    public enum Phase { case ready, back, through }
    public static let full = 42.0            // mm of pull for full power
    public private(set) var phase = Phase.ready
    /// How far back the cue is now, and how far it went, from 0 to 1.
    public private(set) var draw = 0.0, power = 0.0
    /// Moving the cue ball by hand instead of shooting.
    public var placing = false
    /// Taken by the game each frame. `hit` is the power, and how crooked the push was in degrees.
    public var hit: (power: Double, bent: Double)?, turn = 0.0, tilt = 0.0, tip = V2(), slid = V2()
    private var id: Int?, start = V2(), top = V2(), deepest = 0.0, topAt = 0.0, past: [(t: Double, p: V2)] = [], pair: (V2, Double)?, last: [Int: V2] = [:], blocked = false, axis = 0, moved = V2()
    public init() {}
    public func cancel() { phase = .ready; draw = 0; power = 0; deepest = 0; id = nil; past = [] }
    /// Fingers that are down now do nothing until they are lifted.
    public func rest() { cancel(); hit = nil; turn = 0; tilt = 0; slid = V2(); tip = V2(); if !last.isEmpty { blocked = true; pair = nil } }
    /// Call for every trackpad event, with every finger now touching.
    public func update(_ f: [Finger], pressed: Bool, at now: Double) {
        defer { last = Dictionary(f.map { ($0.id, $0.pos) }) { a, _ in a } }
        if pressed {
            if !blocked { cancel(); blocked = true }; pair = nil; let d = f.compactMap { q in last[q.id].map { q.pos - $0 } }.max { simd_length_squared($0) < simd_length_squared($1) } ?? V2(); tip += d; return
        }
        if f.count >= 2 {
            if !blocked || pair == nil { cancel(); blocked = true; axis = 0; moved = V2() }; guard f.count == 2 else { pair = nil; return }; let m = (f[0].pos + f[1].pos) / 2
            if let (was, t) = pair { let d = m - was; if simd_length(d) < 12 { moved += d; let dt = max(now - t, 0.001)
                if axis == 0 && max(abs(moved.x), abs(moved.y)) > 2.5 { axis = abs(moved.x) >= abs(moved.y) ? 1 : 2 }
                if axis != 2 { let v = abs(d.x) / dt; turn += d.x * (0.0010 + 0.0125 * smooth(12, 260, v)) } else { tilt += d.y } } }
            pair = (m, now); return
        }
        pair = nil
        guard let one = f.first else { if phase == .through, !blocked, let p = past.last?.p, (p.y - top.y) / max(deepest, 1) > 0.4 { strike(now) } else { cancel() }; blocked = false; return }
        if blocked { return }
        if placing { if let l = last[one.id] { slid += one.pos - l }; return }
        if id != one.id { cancel(); id = one.id; start = one.pos; top = one.pos; past = [(now, one.pos)]; return }
        past.append((now, one.pos)); past.removeAll { $0.t < now - 0.05 }; let back = start.y - one.pos.y
        switch phase {
        case .ready: if back < 0 { start = one.pos } else if back > 2 { phase = .back; fallthrough }        // sliding up first only makes room
        case .back:
            if back > deepest { deepest = back; top = one.pos; topAt = now } else if back > deepest - 0.5 { topAt = now }
            draw = back / Self.full; power = clamp(deepest / Self.full, 0, 1)
            if deepest - back > 2 {
                // A slow creep forward is changing your mind, not a hit.
                let quick = (deepest - back) / max(now - topAt, 0.001) > 55; if quick { phase = .through; if back <= 1 { strike(now) } } else if now - topAt > 0.08 { deepest = back; top = one.pos; topAt = now; power = clamp(deepest / Self.full, 0, 1); if deepest < 1.5 { let k = one; cancel(); id = k.id; start = k.pos } }
            }
        case .through: draw = max(back, 0) / Self.full; if back <= 1 { strike(now) } else if speed < 10, now - (past.first?.t ?? now) > 0.04 { phase = .back; deepest = back; top = one.pos; topAt = now }
        }
        draw = clamp(draw, 0, 1.15)
    }
    private var speed: Double { guard let a = past.first, let b = past.last, b.t > a.t else { return 0 }; return (b.p.y - a.p.y) / (b.t - a.t) }
    private func strike(_ now: Double) {
        guard hit == nil, let p = past.last?.p else { return }; let d = p - top, a = d.y > 1 ? atan2(d.x, d.y) * 180 / .pi : 0, k = clamp(deepest / Self.full, 0.02, 1), tempo = clamp(speed / (90 + 170 * k), 0.6, 1)
        hit = (k * tempo, a > 0 ? max(a - 7, 0) : min(a + 7, 0)); cancel(); blocked = true
    }
}
