import simd
import PoolCore

/// Somebody standing in the room. Built from round parts, and posed again every frame.
struct Person {
    var at = F2(), face: Float = 0, color = F3(1, 1, 1), look = 0
    /// Leaning over the table, 0 to 1. Arms: 0 hanging, 1 raised to throw. Walking moves the legs.
    var lean: Float = 0, wind: Float = 0, swing: Float = 0, stride: Float = 0, duck: Float = 0, dazed: Float = 0, down: Float = 0, cue = true, holds = false
    static let floor: Float = -0.8
    var way: F3 { F3(cos(face), 0, sin(face)) }
    var head: F3 { F3(at.x, Self.floor + 1.60 - 0.55 * duck - 1.35 * down, at.y) + way * (lean * 0.55) - F3(0, lean * 0.42, 0) }

    func parts(_ t: Float) -> [Thing] {
        var l: [Thing] = []; let skin = [F3(0.62, 0.36, 0.22), F3(0.26, 0.13, 0.07), F3(0.72, 0.45, 0.30), F3(0.42, 0.22, 0.12)][look % 4], hair = [F3(0.03, 0.02, 0.015), F3(0.02, 0.015, 0.015), F3(0.30, 0.13, 0.03), F3(0.45, 0.32, 0.12)][look % 4], shirt = linear(color) * 0.6, pants = [F3(0.02, 0.025, 0.05), F3(0.05, 0.05, 0.055), F3(0.06, 0.04, 0.025), F3(0.015, 0.015, 0.02)][look % 4]
        let f = way, r = F3(-f.z, 0, f.x), up = F3(0, 1, 0), o = F3(at.x, Self.floor, at.y), breath = sin(t * 1.7 + Float(look)) * 0.006, sway = sin(t * 7) * 0.05 * dazed
        // Lying down tips everything over backwards.
        let tip = down > 0.01 ? turn(down * 1.45, r) : matrix_identity_float4x4; func P(_ v: F3) -> F3 { o + (tip * F4(v, 1)).xyz + up * (down * 0.12) }
        func ball(_ c: F3, _ s: F3, _ k: F3, _ m: Mat = .soft) { l.append(Thing(.sphere, float4x4(F4(r, 0), F4(up, 0), F4(f, 0), F4(P(c), 1)) * tipped * size(s), k, m)) }
        var tipped: float4x4 { down > 0.01 ? turn(-down * 1.45, F3(1, 0, 0)) : matrix_identity_float4x4 }
        func limb(_ a: F3, _ b: F3, _ w: Float, _ k: F3, ends: Bool = true) { let p = P(a), q = P(b), d = q - p, n = simd_length(d); guard n > 1e-4 else { return }; let y = d / n, x = normalize(cross(y, abs(y.y) > 0.9 ? f : up)), z = cross(x, y); l.append(Thing(.tube, float4x4(F4(x * w, 0), F4(d, 0), F4(z * w, 0), F4(p, 1)), k)); if ends { l.append(Thing(.sphere, move(p) * size(F3(repeating: w)), k)); l.append(Thing(.sphere, move(q) * size(F3(repeating: w)), k)) } }
        let hipY: Float = 0.90 - 0.40 * duck, hip = up * hipY - f * (lean * 0.10), a = lean * 1.05 + duck * 0.35, spine = up * cos(a) + f * sin(a) + r * sway, front = f * cos(a) - up * sin(a)
        for s in [Float(-1), 1] {       // legs
            let step = sin(stride * 9 + (s > 0 ? 0 : .pi)) * min(1, abs(stride) * 100) * 0.20 * walking, foot = r * (s * 0.11) + f * (step - lean * 0.12 * s) + up * (0.05 + max(0, cos(stride * 9 + (s > 0 ? 0 : .pi))) * 0.06 * walking), top = hip + r * (s * 0.085), knee = (top + foot) / 2 + f * (0.05 + duck * 0.25)
            limb(top, knee, 0.075, pants); limb(knee, foot + up * 0.04, 0.056, pants); ball(foot + f * 0.045, F3(0.052, 0.042, 0.125), F3(0.55, 0.55, 0.57))
        }
        let chest = hip + spine * 0.36, neck = hip + spine * 0.56, head = neck + spine * 0.10 + up * (0.05 * lean) + up * 0.02 + front * (0.02 + 0.05 * lean)
        limb(hip + spine * 0.04, chest - spine * 0.02, 0.128, shirt); ball(chest + spine * 0.04, F3(0.185, 0.15, 0.118 + breath), shirt); limb(neck - spine * 0.04, head, 0.048, skin, ends: false)
        ball(head + up * 0.03, F3(0.092, 0.118, 0.105), skin); ball(head + up * 0.02 + f * 0.105, F3(0.016, 0.02, 0.018), skin * 0.9); for s in [Float(-1), 1] { ball(head + up * 0.045 + f * 0.092 + r * (s * 0.036), F3(0.013, 0.016, 0.010), dazed > 0.3 ? F3(0.8, 0.8, 0.8) : F3(0.01, 0.01, 0.01)); ball(head + up * 0.02 + r * (s * 0.093), F3(0.014, 0.026, 0.018), skin * 0.9) }
        switch look % 4 { case 0: ball(head + up * 0.062 - f * 0.018, F3(0.099, 0.105, 0.108), hair); case 1: ball(head + up * 0.075, F3(0.099, 0.082, 0.112), shirt * 1.2); ball(head + up * 0.075 + f * 0.105, F3(0.075, 0.010, 0.07), shirt * 1.2)
        case 2: ball(head + up * 0.055 - f * 0.022, F3(0.104, 0.112, 0.112), hair); ball(head - up * 0.04 - f * 0.085, F3(0.07, 0.13, 0.05), hair); default: ball(head + up * 0.092, F3(0.093, 0.072, 0.104), hair); limb(head + up * 0.045 + f * 0.105 - r * 0.075, head + up * 0.045 + f * 0.105 + r * 0.075, 0.013, F3(0.01, 0.01, 0.01)) }
        // Arms: the right one throws and swings, the left one reaches for the table when leaning.
        for s in [Float(-1), 1] {
            let sh = chest + spine * 0.12 + r * (s * 0.185); var hand = sh - up * 0.50 + r * (s * 0.05) + f * 0.06 + f * (walking * 0.16 * sin(stride * 9 + (s > 0 ? .pi : 0)))
            if lean > 0.02 { hand = mix3(hand, s < 0 ? chest + f * 0.62 - up * 0.10 : chest + f * 0.02 - up * 0.24 + r * 0.22, lean) } else if s > 0 { hand = mix3(hand, sh + up * 0.30 - f * 0.22, wind); hand = mix3(hand, sh + f * 0.55 + up * 0.04 - r * 0.15, swing) }
            let elbow = (sh + hand) / 2 + r * (s * 0.05) - f * 0.06 - up * 0.02; limb(sh, elbow, 0.050, shirt); limb(elbow, hand, 0.037, skin); ball(hand, F3(0.042, 0.048, 0.042), skin)
            if s > 0 { if holds { l.append(Thing(.sphere, move(P(hand + up * 0.05 + f * 0.02)) * size(F3(repeating: 0.034)), ballColors[(look * 3 + 1) % 7 + 1], .varnish)) } else if cue && lean < 0.02 { let d = swing > 0.02 || wind > 0.02 ? normalize(mix3(up * 0.8 - f * 0.5, f * 0.9 + up * 0.15 - r * 0.7, swing)) : up; l.append(Thing(.cue, along(P(hand) + d * 0.72, -d), color)) } }
        }
        if dazed > 0.05 { for k in 0..<4 { let w = t * 4 + Float(k) * .pi / 2; l.append(Thing(.sphere, move(P(head + up * 0.22) + F3(cos(w) * 0.17, sin(t * 6 + Float(k)) * 0.02, sin(w) * 0.17)) * size(F3(repeating: 0.022)), F3(1, 0.8, 0.1) * 3 * dazed, .glow, glow: 1)) } }
        return l
    }
    var walking: Float = 0
}
/// A cue with its tip at `p`, pointing back along `d`.
func along(_ p: F3, _ d: F3) -> float4x4 { let y = normalize(d), x = normalize(cross(y, abs(y.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0))), z = cross(x, y); return float4x4(F4(x, 0), F4(y, 0), F4(z, 0), F4(p, 1)) }
