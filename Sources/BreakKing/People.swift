import simd
import PoolCore

/// What the graphics chip gets for one person: 19 bones of three rows each, then a colour for every part.
struct Human { var rows: [F4]; var hidden: Set<Int>; var at: F3 }

private let SHO = F3(0.166, 1.435, -0.008), UPPER: Float = 0.285, FORE: Float = 0.255, TILT: Float = 0.68, HIPX: Float = 0.095, HIPY: Float = 0.93, THIGH: Float = 0.43, SHIN: Float = 0.41
private func T(_ x: Float, _ y: Float, _ z: Float) -> float4x4 { move(F3(x, y, z)) }
private func Rx(_ a: Float) -> float4x4 { turn(a, F3(1, 0, 0)) }
private func Ry(_ a: Float) -> float4x4 { turn(a, F3(0, 1, 0)) }
private func Rz(_ a: Float) -> float4x4 { turn(a, F3(0, 0, 1)) }
private func base(_ x: F3, _ y: F3, _ z: F3, _ p: F3) -> float4x4 { float4x4(F4(x, 0), F4(y, 0), F4(z, 0), F4(p, 1)) }
/// Undoes the pose the body was sculpted in.
private let rest: [float4x4] = {
    var l = [T(0, -0.98, 0), T(0, -1.12, 0), T(0, -1.52, 0.01)]
    for q in [Float(1), -1] { let s = T(q * SHO.x, SHO.y, SHO.z) * Rz(q * TILT); l += [s.inverse, (s * T(0, -UPPER, 0)).inverse, (s * T(0, -UPPER - FORE, 0)).inverse] }
    for q in [Float(1), -1] { l += [T(q * HIPX, HIPY, 0).inverse, T(q * HIPX, HIPY - THIGH, 0).inverse, T(q * HIPX, HIPY - THIGH - SHIN, 0).inverse] }
    for d in [(Float(-0.008), Float(0.088)), (-0.010, 0.121)] { for q in [Float(1), -1] { l.append((T(q * SHO.x, SHO.y, SHO.z) * Rz(q * TILT) * T(q * d.0, -UPPER - FORE - d.1, 0)).inverse) } }; return l
}()

/// Somebody in the room: a sculpted body on a skeleton that is posed again every frame.
struct Person {
    var at = F2(), face: Float = 0, color = F3(1, 1, 1), look = 0
    /// Leaning over the table, 0 to 1. Winding up and swinging, walking, ducking, dizzy, on the floor.
    var lean: Float = 0, wind: Float = 0, swing: Float = 0, stride: Float = 0, duck: Float = 0, dazed: Float = 0, down: Float = 0, walking: Float = 0, pitch: Float = 0
    /// What is in the right hand (nil: the cue), and the cue itself while shooting: where the tip is, and the way back to the butt.
    var tool: Tool?, style = 0, tip = F3(), back = F3(0, 0, 1), gaze: F3?
    /// Seen from inside: the head is left out.
    var inside = false
    static let floor: Float = -0.8
    var way: F3 { F3(cos(face), 0, sin(face)) }
    var head: F3 { F3(at.x, Self.floor + 1.67 - 0.46 * duck - 1.35 * down, at.y) + way * (0.05 + lean * 0.50) - F3(0, lean * 0.44, 0) }

    private static let skins = [F3(0.56, 0.31, 0.19), F3(0.17, 0.075, 0.040), F3(0.62, 0.38, 0.26), F3(0.32, 0.155, 0.080)], hairs = [F3(0.022, 0.014, 0.010), F3(0.010, 0.008, 0.007), F3(0.20, 0.085, 0.028), F3(0.055, 0.030, 0.016)]
    private static let legs = [F3(0.020, 0.032, 0.070), F3(0.030, 0.030, 0.034), F3(0.105, 0.080, 0.052), F3(0.026, 0.040, 0.062)], shoes = [F3(0.30, 0.29, 0.27), F3(0.018, 0.016, 0.015), F3(0.075, 0.035, 0.018), F3(0.35, 0.34, 0.33)]

    /// The middle of the right hand.
    func palm(_ t: Float) -> F3 { let (h, _) = build(t), v = F4(-SHO.x - sin(TILT) * (UPPER + FORE + 0.075), SHO.y - cos(TILT) * (UPPER + FORE + 0.075), SHO.z, 1); return F3(dot(h.rows[24], v), dot(h.rows[25], v), dot(h.rows[26], v)) }
    /// The body, and whatever it is holding.
    func build(_ t: Float) -> (Human, [Thing]) {
        var B = [float4x4](repeating: matrix_identity_float4x4, count: 19), things: [Thing] = [], curl: (Float, Float) = (0.35, 0.35); let id = Float(look) * 2.3 + 0.7, k = min(walking / 0.55, 1), jog = min(max((walking - 0.75) / 0.7, 0), 1), idle = 1 - k, P = stride * 4, up1 = 1 - down
        func bump(_ p: Float, _ c: Float, _ w: Float) -> Float { var d = (p - c).truncatingRemainder(dividingBy: 2 * .pi); if d > .pi { d -= 2 * .pi }; if d < -.pi { d += 2 * .pi }; return exp(-(d / w) * (d / w)) }
        // Bending at the hips to shoot, and the legs that go with it.
        let hipTilt = 0.62 * lean + 0.25 * duck, chest = 0.62 * lean + 0.30 * duck + 0.45 * dazed * 0.3; var leg: [(Float, Float, Float)] = [], py: Float = 0
        for q in [Float(1), -1] { let f = P + (q > 0 ? 0 : .pi); var hip = k * (mixf(0.40, 0.80, jog) * cos(f) + mixf(0.05, 0.24, jog)) + idle * (q > 0 ? 0.03 : 0), knee = 0.05 + k * (mixf(0.16, 0.36, jog) * bump(f, 0.6, 0.55) + mixf(0.98, 1.75, jog) * bump(f, 4.5, 0.9)) + (q > 0 ? idle * (0.07 + 0.04 * sin(t * 0.4 + id)) : 0), foot = k * (-0.28 * bump(f, 0, 0.45) + 0.62 * bump(f, 3.25, 0.6) + 0.4 * bump(f, 4.3, 0.8))
            hip += duck * 0.95 + lean * (q > 0 ? 0.34 : -0.16); knee += duck * 1.75 + lean * (q > 0 ? 0.22 : 0.04); if down > 0 { hip = mixf(hip, q > 0 ? 0.5 : 0.1, down); knee = mixf(knee, q > 0 ? 0.9 : 0.25, down); foot = mixf(foot, 0.5, down) }; leg.append((hip, knee, foot)); py = max(py, THIGH * cos(hip) + SHIN * cos(hip - knee)) }
        py += 0.14 + jog * 0.05 * abs(sin(P)); let sway = idle * 0.012 * sin(t * 0.55 + id) + dazed * 0.05 * sin(t * 6), br = sin(t * 1.7 + id) * 0.012, s = sin(P), c = cos(P), o = F3(at.x, Self.floor, at.y)
        let r = move(o + F3(0, down * 0.13, 0) - way * (0.16 * lean)) * Ry(.pi / 2 - face) * Rx(-down * 1.52), twist = -0.42 * lean + (tool != nil ? 0.5 * swing - 0.35 * wind : 0) * up1
        func joint(_ i: Int, _ p: float4x4, _ x: Float, _ y: Float, _ z: Float, _ a: Float, _ b: Float, _ c: Float) { B[i] = p * T(x, y, z) * Ry(b) * Rx(a) * Rz(c) }
        joint(0, r, sway + k * 0.012 * s, py, 0, jog * 0.10 + hipTilt, k * 0.10 * c, k * -0.035 * s + sway); joint(1, B[0], 0, 0.14, 0, 0.02 + br * 0.5 + jog * 0.12 + k * 0.03 + chest, -k * 0.10 * c + twist, k * 0.03 * s - sway * 1.5)
        // The head looks at what is going on.
        var nod: Float = -0.02 - (hipTilt + chest) * 0.86 + (tool != nil ? -pitch * 0.4 : 0), side = -twist + idle * 0.10 * sin(t * 0.31 + id * 3) * sin(t * 0.13 + id); if let g = gaze, down < 0.1 { let v = (r.inverse * F4(g, 1)).xyz - F3(0, py + 0.66, 0); if v.z > 0.05 { side = min(max(atan2(v.x, v.z), -0.9), 0.9) - twist; if lean < 0.3 { nod = min(max(-atan2(v.y, simd_length(F2(v.x, v.z))), -0.5), 0.55) - hipTilt - chest } } }
        joint(2, B[1], 0, 0.40, -0.01, nod, side, 0); if inside { B[2] = B[2] * size(F3(repeating: 0.001)) }
        for (n, q) in [Float(1), -1].enumerated() { let a = 3 + n * 3, l = 9 + n * 3, sw = -cos(P + (q > 0 ? 0 : .pi)) * k; var up = sw * mixf(0.36, 0.72, jog) + 0.03, el = 0.24 + k * 0.12 + jog * 1.2 + max(0, sw) * 0.35, out = 0.10 + jog * 0.05 + br; if down > 0 { up = mixf(up, 2.2 - Float(n) * 0.7, down); out = mixf(out, 0.6, down); el = mixf(el, 0.7, down) }
            joint(a, B[1], q * SHO.x, SHO.y - 1.12, SHO.z, -up, 0, q * out); joint(a + 1, B[a], 0, -UPPER, 0, -el, 0, 0); joint(a + 2, B[a + 1], 0, -FORE, 0, -0.08, 0, q * -0.05); let (h, kn, ft) = leg[n]
            joint(l, B[0], q * HIPX, HIPY - 0.98, 0, -h - hipTilt, q * lean * 0.25, q * (idle * 0.035 + lean * 0.06)); joint(l + 1, B[l], 0, -THIGH, 0, kn, 0, 0); joint(l + 2, B[l + 1], 0, -SHIN, 0, ft + h - kn, q * 0.12, 0) }
        /// Bends an arm so that the wrist reaches `to`, the fingers point along `d` and the palm faces `p`.
        func reach(_ q: Float, _ to: F3, _ d: F3, _ p: F3, _ w: Float, _ pole: F3) {
            let a = q > 0 ? 3 : 6; guard w > 0.01 else { return }; var to = to, D = normalize(d), palm = p; if w < 0.995 { let e = B[a + 2]; to = mix3(e.columns.3.xyz, to, w); D = normalize(mix3(-e.columns.1.xyz, D, w)); palm = normalize(mix3(-q * e.columns.0.xyz, palm, w)) }
            let S = (B[1] * F4(q * SHO.x, SHO.y - 1.12, SHO.z, 1)).xyz; var v = to - S; let L = min(max(simd_length(v), 0.14), UPPER + FORE - 0.004); v = normalize(v); let c = min(max((UPPER * UPPER + L * L - FORE * FORE) / (2 * UPPER * L), -1), 1), s = (1 - c * c).squareRoot(); var pl = (r * F4(pole, 0)).xyz; pl = normalize(pl - v * dot(pl, v)); let E = S + v * (UPPER * c) + pl * (UPPER * s), H = S + v * L
            var Y = normalize(S - E), Z = H - E; Z = normalize(Z - Y * dot(Z, Y)); let X = cross(Y, Z), z0 = simd_quatf(from: normalize(-B[1].columns.1.xyz), to: -Y).act(B[1].columns.2.xyz), x0 = cross(Y, z0), h = atan2(dot(Z, x0), dot(Z, z0)) * 0.5, zz = z0 * cos(h) + x0 * sin(h); B[a] = base(cross(Y, zz), Y, zz, S)
            Y = normalize(E - H); Z = normalize(cross(X, Y)); let hy = -D; var hx = -q * palm; hx = normalize(hx - hy * dot(hx, hy)); let hz = cross(hx, hy), tw = atan2(-dot(hz, X), dot(hz, Z)) * -0.5; B[a + 1] = base(X * cos(tw) - Z * sin(tw), Y, Z * cos(tw) + X * sin(tw), E); B[a + 2] = base(hx, hy, hz, H)
        }
        let high = py + 0.14 + SHO.y - 1.12
        func world(_ v: F3) -> F3 { (r * F4(v, 1)).xyz }; func dir(_ v: F3) -> F3 { normalize((r * F4(v, 0)).xyz) }
        /// Closes the right hand round something that stands along `u`, and says where that is.
        func grip(_ p: F3, _ u: F3, _ d: F3, _ w: Float = 1, pole: F3 = F3(-0.6, -0.75, -0.1)) -> float4x4 { let u = normalize(u), f = normalize(d - u * dot(d, u)), x = cross(u, f); curl.1 = 2.5; reach(-1, p, f, x, w, pole); let H = B[8].columns.3.xyz; return base(x, u, f, H + f * 0.066 + x * 0.028) }
        if down < 0.5 {
            if lean > 0.02 {        // over the shot: the left hand makes the bridge, the right one holds the butt
                let b = tip + back * 0.24, S = (B[1] * F4(SHO.x, SHO.y - 1.12, SHO.z, 1)).xyz; var h = b - F3(0, 0.012, 0); let far = simd_length(h - S); if far > 0.52 { var u: Float = 0.24; while u < 1.1, simd_length(tip + back * u - S) > 0.52 { u += 0.02 }; h = tip + back * u - F3(0, 0.03, 0) }; let f = normalize(-F3(back.x, 0, back.z)); curl.0 = 0.55 * lean + 0.3; reach(1, h - f * 0.10 + F3(0, 0.035, 0), f - F3(0, 0.12, 0), F3(0, -1, 0), lean, F3(0.5, -0.5, -0.2))
                let p = tip + back * 1.18, x = normalize(cross(back, F3(0, 1, 0))); curl.1 = 0.35 + 2.1 * lean; reach(-1, p + F3(0, 0.085, 0), F3(0, -1, 0) + back * 0.1, x * (dot(x, dir(F3(1, 0, 0))) > 0 ? 1 : -1), lean, F3(-0.3, 0.9, -0.5))
            } else if let k = tool {
                let A = inside ? r * T(0, high + 0.24, 0.05) * Rx(-pitch) * T(0, -0.05, 0.10) : r * T(0, high, 0) * Rx(-pitch * 0.8), sw = swing, wd = wind; func at(_ v: F3) -> F3 { (A * F4(v, 1)).xyz }; func w(_ v: F3) -> F3 { normalize((A * F4(v, 0)).xyz) }; func mixed(_ a: F3, _ b: F3, _ c: F3) -> F3 { mix3(mix3(a, b, wd), c, sw) }; var m: float4x4
                switch k {
                case .ball, .chicken: m = grip(at(mixed(F3(-0.20, -0.22, 0.34), F3(-0.30, 0.12, 0.02), F3(-0.02, -0.02, 0.52))), w(mixed(F3(0.2, 1, 0.1), F3(0, 1, -0.4), F3(0, 0.5, 1))), w(mixed(F3(0.1, 0.1, 1), F3(0, 0.6, 1), F3(0.2, -0.6, 1))))
                case .horn: m = grip(at(mixed(F3(-0.19, -0.23, 0.34), F3(-0.10, -0.10, 0.36), F3(-0.10, -0.06, 0.44))), w(F3(0.05, 1, 0.05)), w(F3(0.35, 0, 1)))
                case .stick: m = grip(at(mixed(F3(-0.21, -0.24, 0.30), F3(-0.34, 0.06, 0.02), F3(0.02, -0.06, 0.46))), w(mixed(F3(0.12, 1, 0.35), F3(-0.5, 0.8, -0.5), F3(0.45, 0.25, 1))), w(mixed(F3(0.1, -0.2, 1), F3(-0.3, 0.7, 0.6), F3(0.7, -0.6, 0.2))))
                case .slap: curl.1 = 0.12; let f = w(mixed(F3(0.05, 0.75, 0.65), F3(-0.5, 0.7, 0.4), F3(0.75, 0.30, 0.65))); reach(-1, at(mixed(F3(-0.22, -0.20, 0.34), F3(-0.44, 0.02, 0.16), F3(0.12, -0.03, 0.44))), f, w(mixed(F3(0.8, 0, 0.5), F3(0.4, 0, 1), F3(0.6, 0.1, -0.7))), 1, F3(-0.8, -0.5, 0)); m = B[8]
                case .drink: m = grip(at(mixed(F3(-0.17, -0.22, 0.36), F3(-0.22, -0.16, 0.24), F3(-0.05, -0.08, 0.52))), w(mixed(F3(0, 1, 0.05), F3(0, 1, -0.25), F3(0.05, 0.1, 1))), w(mixed(F3(0.35, 0, 1), F3(0.35, 0, 1), F3(0.35, -1, 0.3))))
                case .chalk: m = grip(at(mixed(F3(-0.19, -0.22, 0.34), F3(-0.28, 0.04, 0.10), F3(-0.05, -0.05, 0.50))), w(mixed(F3(0.1, 1, 0.1), F3(0, 1, -0.4), F3(0, 0.4, 1))), w(mixed(F3(0.2, 0.1, 1), F3(0, 0.6, 1), F3(0.2, -0.6, 1))))
                case .flash: m = grip(at(mixed(F3(-0.16, -0.24, 0.36), F3(-0.075, -0.075, 0.33), F3(-0.075, -0.06, 0.33))), w(F3(0, 1, 0)), w(F3(0.25, 0, 1)))
                }
                things += k.things(m, color)
            } else {        // waiting, with the cue standing on the floor
                let h = F3(-0.27, high - 0.27 + 0.02 * s * k, 0.21 + 0.06 * k), m = grip(world(h), dir(F3(0.07, 1, -0.02 + 0.10 * k)), dir(F3(0.25, 0, 1))), g = m.columns.3.xyz, u = m.columns.1.xyz; things.append(Thing(.cue, along(g + u * (1.452 - max(g.y - Self.floor, 0.1) - 0.05 * k), -u), color, .cue, 0, Float(style)))
            }
        }
        for (n, q) in [Float(1), -1].enumerated() { let c = n == 0 ? curl.0 : curl.1; B[15 + n] = B[5 + n * 3] * T(q * -0.008, -0.088, 0) * Rz(-q * c * 0.48); B[17 + n] = B[15 + n] * T(q * -0.002, -0.033, 0) * Rz(-q * c * 0.52) }
        var rows: [F4] = []; rows.reserveCapacity(71); for i in 0..<19 { let m = (B[i] * rest[i]).transpose; rows += [m.columns.0, m.columns.1, m.columns.2] }
        // Four different people. The shirt says who plays.
        let i = look % 4, shirt = mix3(linear(color), F3(repeating: 0.12), 0.35) * 0.50, skin = Self.skins[i], hair = Self.hairs[i], hat = shirt * 0.35 + F3(repeating: 0.012); rows += [shirt, Self.legs[i], skin, hair, Self.shoes[i], F3(), hat, F3(0.66, 0.63, 0.59), [F3(0.10, 0.045, 0.02), F3(0.03, 0.015, 0.008), F3(0.05, 0.12, 0.17), F3(0.04, 0.02, 0.01)][i], hair, shirt, F3(repeating: 0.010), F3(), hat].map { F4($0, 1) }
        var hidden: Set<Int> = [5, 12]; hidden.formUnion([[6, 9, 11, 13], [3, 6, 9, 10], [3, 6, 11, 13, 10], [3, 9, 11, 13]][i])
        if dazed > 0.05 && !inside { let h = B[2].columns.3.xyz + F3(0, 0.40 * (1 - down), 0); for k in 0..<4 { let w = t * 4 + Float(k) * .pi / 2; things.append(Thing(.sphere, move(h + F3(cos(w) * 0.17, sin(t * 6 + Float(k)) * 0.02, sin(w) * 0.17)) * size(F3(repeating: 0.016)), F3(1, 0.75, 0.1) * 3 * dazed, .glow, glow: 1)) } }
        return (Human(rows: rows, hidden: hidden, at: o + F3(0, 1, 0)), things)
    }
}
/// A cue with its tip at `p`, pointing back along `d`.
func along(_ p: F3, _ d: F3) -> float4x4 { let y = normalize(d), x = normalize(cross(y, abs(y.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0))), z = cross(x, y); return float4x4(F4(x, 0), F4(y, 0), F4(z, 0), F4(p, 1)) }

/// Things to annoy whoever is shooting with.
enum Tool: Int, CaseIterable { case ball, horn, stick, slap, drink, chalk, flash, chicken
    var name: String { ["Pool ball", "Air horn", "Pool stick", "Slap", "Drink", "Chalk dust", "Camera", "Rubber chicken"][rawValue] }
    var about: String { ["Cracks their screen", "Shakes them silly", "Knocks them flat", "Spins their head", "Soaked and wobbly", "Thick fog", "Blinds them", "Flips them over"][rawValue] }
    /// Seconds between uses, and how near it has to be. Thrown things go anywhere.
    var pause: Double { [2.5, 5, 4, 3, 6, 6, 6, 4][rawValue] }
    var range: Float { [99, 4.5, 1.9, 1.3, 2.4, 2.4, 4.0, 99][rawValue] }
    /// What it takes off somebody's health, and how far it puts their aim off.
    var hurt: Double { [0.17, 0, 0.20, 0.12, 0.03, 0, 0, 0.06][rawValue] }
    var bother: Double { [0.06, 0.06, 0.12, 0.09, 0.08, 0.10, 0.10, 0.05][rawValue] }
    /// How many seconds it goes on for whoever it happened to, and how far it knocks the cue round at once.
    var lasts: Double { [7, 5, 5, 5, 9, 9, 6, 7][rawValue] }
    var knock: Double { [0.14, 0, 0.9, 0.55, 0, 0, 0, 0.18][rawValue] }

    /// The thing itself, standing along the second axis of `m`, held at its middle.
    func things(_ m: float4x4, _ color: F3) -> [Thing] {
        var l: [Thing] = []; func add(_ s: Shape, _ p: F3, _ z: F3, _ c: F3, _ k: Mat = .varnish, spin: float4x4 = matrix_identity_float4x4, glow: Float = 1, _ n: Float = 0, _ w: Float = 0) { l.append(Thing(s, m * move(p) * spin * size(z), c, k, glow: glow, n, w)) }; func lean(_ a: Float) -> float4x4 { turn(a, F3(1, 0, 0)) }
        switch self {
        case .ball: add(.ball, F3(0.012, 0.03, 0.012), F3(repeating: 0.0286), ballColors[3], .ball, spin: turn(2.2, normalize(F3(0.3, 1, 0.2))), 3, -1)
        case .horn: let red = F3(0.50, 0.015, 0.015), black = F3(0.015, 0.015, 0.017); add(.tube, F3(0, -0.075, 0), F3(0.027, 0.125, 0.027), red); add(.tube, F3(0, -0.035, 0), F3(0.0274, 0.045, 0.0274), F3(0.70, 0.68, 0.62)); add(.sphere, F3(0, 0.050, 0), F3(0.027, 0.012, 0.027), F3(0.75, 0.75, 0.78), .metal); add(.tube, F3(0, 0.055, 0), F3(0.010, 0.022, 0.010), black); add(.cube, F3(0, 0.082, -0.004), F3(0.022, 0.018, 0.040), black); add(.bell, F3(0, 0.084, 0.012), F3(1, 1, 1), red, spin: lean(.pi / 2))
        case .stick: l.append(Thing(.cue, m * move(F3(0, 1.10, 0)) * lean(.pi), color, .cue, 0, 0))
        case .slap: break
        case .drink: add(.cup, F3(0, -0.055, 0), F3(1, 1, 1), F3(0.55, 0.012, 0.015)); add(.tube, F3(0, 0.050, 0), F3(0.0405, 0.0015, 0.0405), F3(0.30, 0.11, 0.012), .varnish); for (x, z) in [(Float(0.012), Float(0.010)), (-0.016, -0.004), (0.004, -0.020)] { add(.cube, F3(x, 0.052, z), F3(repeating: 0.016), F3(0.62, 0.70, 0.75), .varnish, spin: turn(x * 60, normalize(F3(1, 1, 0.3)))) }
        case .chalk: let b = F3(0.03, 0.17, 0.42); add(.cube, F3(0.005, 0.02, 0.012), F3(0.042, 0.040, 0.042), b * 0.6); add(.cube, F3(0.005, 0.0405, 0.012), F3(0.040, 0.004, 0.040), b * 1.8, .soft); add(.sphere, F3(0.005, 0.0425, 0.012), F3(0.015, 0.0022, 0.015), b * 0.8, .soft)
        case .flash: let k = F3(0.016, 0.016, 0.018); add(.cube, F3(0.045, 0.02, 0.005), F3(0.135, 0.082, 0.045), k, .soft); add(.cube, F3(0.045, 0.048, 0.005), F3(0.136, 0.022, 0.046), F3(0.55, 0.55, 0.57), .metal); add(.tube, F3(0.050, 0.014, 0.026), F3(0.031, 0.040, 0.031), k, spin: lean(.pi / 2)); add(.tube, F3(0.050, 0.014, 0.0665), F3(0.026, 0.001, 0.026), F3(0.03, 0.035, 0.09), spin: lean(.pi / 2)); add(.tube, F3(0.050, 0.014, 0.060), F3(0.033, 0.006, 0.033), F3(0.6, 0.6, 0.62), .metal, spin: lean(.pi / 2)); add(.cube, F3(0.045, 0.085, 0.005), F3(0.055, 0.048, 0.040), k, .soft); add(.cube, F3(0.045, 0.087, 0.026), F3(0.046, 0.034, 0.003), F3(0.9, 0.92, 1.0) * 1.3, .glow)
        case .chicken: let y = F3(0.80, 0.50, 0.03), o = F3(0.80, 0.20, 0.01), r = F3(0.62, 0.02, 0.02); add(.sphere, F3(0, -0.035, 0), F3(0.036, 0.062, 0.034), y); add(.tube, F3(0, 0.010, 0), F3(0.015, 0.090, 0.015), y); add(.sphere, F3(0, 0.112, 0.003), F3(0.022, 0.026, 0.024), y); add(.sphere, F3(0, 0.108, 0.028), F3(0.008, 0.006, 0.018), o); for k in 0..<3 { add(.sphere, F3(0, 0.140 - Float(k) * 0.004, 0.014 - Float(k) * 0.013), F3(0.005, 0.011, 0.008), r) }; add(.sphere, F3(0, 0.090, 0.024), F3(0.005, 0.010, 0.005), r); for s in [Float(-1), 1] { add(.sphere, F3(s * 0.017, 0.118, 0.014), F3(repeating: 0.0065), F3(0.8, 0.8, 0.8)); add(.sphere, F3(s * 0.0205, 0.118, 0.017), F3(repeating: 0.0035), F3(0.01, 0.01, 0.01)); add(.sphere, F3(s * 0.036, -0.030, -0.004), F3(0.008, 0.036, 0.022), y * 0.9); add(.tube, F3(s * 0.014, -0.135, 0), F3(0.0055, 0.050, 0.0055), o); add(.sphere, F3(s * 0.014, -0.136, 0.010), F3(0.010, 0.004, 0.018), o) }
        }
        return l
    }
}
