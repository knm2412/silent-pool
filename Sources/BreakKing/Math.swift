import simd
import PoolCore

typealias F2 = SIMD2<Float>
typealias F3 = SIMD3<Float>
typealias F4 = SIMD4<Float>
extension F4 { var xyz: F3 { F3(x, y, z) } }
extension F3 { init(_ v: V3) { self.init(Float(v.x), Float(v.y), Float(v.z)) } }
extension V3 { init(_ v: F3) { self.init(Double(v.x), Double(v.y), Double(v.z)) } }
func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func mix3(_ a: F3, _ b: F3, _ t: Float) -> F3 { a + (b - a) * t }
func smoothf(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
func easing(_ k: Float, _ dt: Float) -> Float { 1 - exp(-k * dt) }

func perspective(tanX: Float, tanY: Float, near: Float) -> float4x4 {       // far away is 0, which keeps distant things from flickering
    float4x4(F4(1 / tanX, 0, 0, 0), F4(0, 1 / tanY, 0, 0), F4(0, 0, 0, -1), F4(0, 0, near, 0))
}
func viewMatrix(eye: F3, right r: F3, up u: F3, fwd f: F3) -> float4x4 {
    float4x4(F4(r.x, u.x, -f.x, 0), F4(r.y, u.y, -f.y, 0), F4(r.z, u.z, -f.z, 0), F4(-dot(r, eye), -dot(u, eye), dot(f, eye), 1))
}
/// Orthographic light matrix for a box round `c`.
func lightMatrix(center c: F3, sun: F3, right rx: Float, up uy: Float, depth d: Float) -> float4x4 {
    let r = normalize(cross(F3(0, 1, 0), sun)), u = cross(sun, r), f = -sun
    return float4x4(F4(r.x / rx, u.x / uy, f.x / (2 * d), 0), F4(r.y / rx, u.y / uy, f.y / (2 * d), 0), F4(r.z / rx, u.z / uy, f.z / (2 * d), 0), F4(-dot(r, c) / rx, -dot(u, c) / uy, 0.5 - dot(f, c) / (2 * d), 1))
}
func move(_ v: F3) -> float4x4 { float4x4(F4(1, 0, 0, 0), F4(0, 1, 0, 0), F4(0, 0, 1, 0), F4(v, 1)) }
func size(_ v: F3) -> float4x4 { float4x4(diagonal: F4(v, 1)) }
func turn(_ a: Float, _ axis: F3) -> float4x4 { float4x4(simd_quatf(angle: a, axis: axis)) }

struct Camera { var eye = F3(0, 3, 6), look = F3(0, 1, -20), fov: Float = 50, roll: Float = 0 }
