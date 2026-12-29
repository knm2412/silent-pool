#include <metal_stdlib>
using namespace metal;

constant bool CUT [[function_constant(0)]];        // only the table has holes in it. Everything else skips that, and hidden parts are never shaded

struct U {
    float4x4 vp; float4 cam;            // w is the time
    float4 right, up, fwd;              // w: half width, half height, near
    float4 cloth, wood, trim, lamp, sky;    // cloth.w room, wood.w grain direction, trim.w count of posts, lamp.w exposure, sky: strength, turn, eye height, floor shade
    float4 table;                       // half length, half width, frame, rail height
    float4 mouth[6];                    // x, z, radius
    float4 balls[16];                   // x, y, z, 1 if it is there
    float4 tint[16];
    float4 posts[4];
    float4 sh[9];                       // the light of the room from every side
};
struct Vert { packed_float3 p, n; packed_float2 uv; packed_float3 c; float mat; };
struct Inst { float4x4 m; float4 tint; float4 more; };      // tint.w > 0 replaces the colour. more.x: what it is, more.y: gloss or glow
struct VOut { float4 at [[position]]; float3 p [[centroid_perspective]], n [[centroid_perspective]], c, local [[centroid_perspective]]; float2 uv [[centroid_perspective]]; float mat [[flat]]; float4 more [[flat]]; };
constexpr sampler rep(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
constexpr sampler clip(filter::linear, mip_filter::linear, address::clamp_to_edge);
constant float R = 0.028575, FLOOR = -0.80, WIDE = 4.6;

vertex VOut thingV(uint i [[vertex_id]], uint k [[instance_id]], const device Vert *v [[buffer(0)]], const device Inst *inst [[buffer(1)]], constant U &u [[buffer(2)]]) {
    VOut o; Vert a = v[i]; Inst t = inst[k]; float4 w = t.m * float4(a.p, 1); o.p = w.xyz; o.at = u.vp * w; float3 n = a.n;
    float3 x = t.m[0].xyz, y = t.m[1].xyz, z = t.m[2].xyz; o.n = x * n.x / dot(x, x) + y * n.y / dot(y, y) + z * n.z / dot(z, z);
    o.local = a.p; o.c = t.tint.w > 0 && a.mat < 0.5 ? a.c * t.tint.rgb : float3(a.c); o.uv = a.uv; o.mat = a.mat > 0.5 ? a.mat : t.more.x; o.more = t.more; return o;
}

static float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
static float3 lampAt(int i) { return float3((i - 1) * 0.80, 1.20, 0); }

/// The balls close enough to matter here, one bit each. Most of the cloth has none, and then all of this costs nothing.
static uint close(float3 p, constant U &u) { uint m = 0; for (int i = 0; i < 16; i++) { float3 d = u.balls[i].xyz - p; if (u.balls[i].w > 0.5 && dot(d, d) < 0.04) m |= 1u << i; } return m; }
/// How much of a round lamp a point can see past the balls and posts.
static float seen(float3 p, float3 L, float D, uint m, constant U &u) {
    float s = 1; while (m) { int i = ctz(m); m &= m - 1; float3 o = u.balls[i].xyz - p; float b = dot(o, L); if (b < 0.004) continue; float h = sqrt(max(dot(o, o) - b * b, 0.0)), w = 0.17 * b / D + 0.0008; s *= smoothstep(R - w, R + w, h); }
    for (int i = 0; i < int(u.trim.w); i++) { float2 o = u.posts[i].xz - p.xz, d = L.xz; float l = length(d); if (l < 1e-3 || dot(o, o) > 0.09) continue; d /= l; float b = dot(o, d); if (b < 0) continue; float h = abs(o.x * d.y - o.y * d.x), y = p.y + L.y / l * b; s *= mix(1.0, smoothstep(0.022, 0.036, h), smoothstep(0.095, 0.07, y)); }
    return s;
}
/// Shade where a ball touches or nearly touches something.
static float tucked(float3 p, float3 n, uint m, constant U &u) {
    float s = 1; while (m) { int i = ctz(m); m &= m - 1; float3 d = u.balls[i].xyz - p; float q = dot(d, d), l = sqrt(q); s *= 1 - 0.85 * saturate(dot(n, d) / l) * min(R * R / q, 1.0) * step(R * 0.98, l + 0.001); }
    for (int i = 0; i < int(u.trim.w); i++) { float l = length(u.posts[i].xz - p.xz); s *= 1 - 0.6 * exp(-max(l - 0.03, 0.0) * 45); } return s;
}
static float3 open(float3 v) { float3 x = min(pow(v, 2.2), 0.985); return x / (1 - x); }
/// The photographed room, stood on the floor so that it moves rightly as the camera does.
static float3 room(float3 o, float3 d, float lod, constant U &u, texture2d<float> art, thread float &shade) {
    float3 c = float3(0, FLOOR + u.sky.z, 0), p; shade = 1; float a = dot(d.xz, d.xz) + 1e-7, b = dot(o.xz, d.xz), k = dot(o.xz, o.xz) - WIDE * WIDE, t = (-b + sqrt(max(b * b - a * k, 0.0))) / a; p = o + d * t;
    if (p.y < FLOOR) { p = o + d * ((FLOOR - o.y) / d.y); float2 e = abs(p.xz) - float2(u.table.x + 0.15, u.table.y + 0.15); float q = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0); shade = mix(u.sky.w, 1.0, smoothstep(-0.25, 0.75, q)); }
    float3 v = normalize(p - c); float2 uv = float2(atan2(v.z, v.x) / 6.2831853 + u.sky.y, acos(clamp(v.y, -1.0, 1.0)) / 3.14159265); return open(art.sample(rep, uv, level(lod)).rgb) * u.sky.x * shade;
}
static float3 around(float3 n, constant U &u) { float3 c = u.sh[0].rgb + u.sh[1].rgb * n.y + u.sh[2].rgb * n.z + u.sh[3].rgb * n.x + u.sh[4].rgb * n.x * n.y + u.sh[5].rgb * n.y * n.z + u.sh[6].rgb * (3 * n.z * n.z - 1) + u.sh[7].rgb * n.x * n.z + u.sh[8].rgb * (n.x * n.x - n.y * n.y); return max(c, 0.0) * u.sky.x; }
/// What a ray sees: lamps, balls, table and room. This is what every shiny thing reflects.
static float3 sees(float3 o, float3 d, float lod, int skip, constant U &u, texture2d<float> art) {
    if (d.y > 0.02) { float t = (1.20 - o.y) / d.y; float2 q = (o + d * t).xz; for (int i = 0; i < 3; i++) { float r = length(q - lampAt(i).xz), w = 0.006 + lod * 0.012; float g = smoothstep(0.17 + w, 0.17 - w, r); if (g > 0) { float3 c = u.lamp.rgb * mix(1.6, 16.0, smoothstep(0.115 + w, 0.085 - w, r)); float s; return g > 0.99 ? c : mix(room(o, d, lod, u, art, s), c, g); } } }
    float best = 1e6; int hit = -1; if (skip > -2) for (int i = 0; i < 16; i++) { if (i == skip || u.balls[i].w < 0.5) continue; float3 c = u.balls[i].xyz - o; float b = dot(c, d), k = b * b - dot(c, c) + R * R; if (k > 0 && b > 0) { float t = b - sqrt(k); if (t > 0.0005 && t < best) { best = t; hit = i; } } }
    if (hit >= 0) { float3 p = o + d * best, n = (p - u.balls[hit].xyz) / R; float up = saturate(n.y); return u.tint[hit].rgb * (u.lamp.rgb * (0.08 + 0.95 * up) + around(n, u) * 0.6 + u.cloth.rgb * saturate(-n.y) * 0.5) + pow(up, 40.0) * u.lamp.rgb * 2; }
    if (d.y < -0.001 && o.y > -0.02) {
        float t = -o.y / d.y; float3 p = o + d * t; if (abs(p.x) < u.table.x + 0.01 && abs(p.z) < u.table.y + 0.01) { float s = 1; if (skip > -2) for (int i = 0; i < 16; i++) { if (u.balls[i].w < 0.5) continue; float2 e = u.balls[i].xz - p.xz; s *= 1 - 0.75 * exp(-dot(e, e) / (R * R * 1.3)); } return u.cloth.rgb * u.lamp.rgb * s * 1.1; }
        t = (u.table.w - o.y) / d.y; p = o + d * t; if (t > 0 && abs(p.x) < u.table.x + u.table.z && abs(p.z) < u.table.y + u.table.z) return (abs(p.x) < u.table.x + 0.05 && abs(p.z) < u.table.y + 0.05 ? u.cloth.rgb : u.wood.rgb * 0.25) * u.lamp.rgb * 0.8;
    }
    float s; return room(o, d, lod, u, art, s);
}
static float3 lit(float3 p, float3 n, float3 v, float3 base, float rough, float shine, bool near, constant U &u) {
    uint m = near ? close(p, u) : 0; float hide = near ? tucked(p, n, m, u) : 1; float3 c = base * around(n, u) * hide; float a = rough * rough, a2 = a * a, nv = saturate(dot(n, v)) + 1e-3;
    for (int i = 0; i < 3; i++) { float3 L = lampAt(i) - p; float D = length(L); L /= D; float k = saturate(dot(n, L)); if (k <= 0) continue; float s = near ? seen(p, L, D, m, u) : 1; float fall = 0.60 / (D * D + 0.10) * smoothstep(0.22, 0.95, L.y); float3 h = normalize(L + v); float nh = saturate(dot(n, h)), q = nh * nh * (a2 - 1) + 1, g = a2 / (3.14159 * q * q + 1e-6) / (4 * mix(k * nv * 4, 1.0, 0.5)); c += u.lamp.rgb * 1.75 * fall * s * k * (base * mix(1.0, hide, 0.35) + shine * min(g, 12.0)); }
    return c;
}
struct Cov { float4 c [[color(0)]]; };
static float hole(float2 q, constant U &u, float grow) { float d = 9; for (int i = 0; i < 6; i++) d = min(d, length(q - u.mouth[i].xy) - u.mouth[i].z - grow); return d; }

static float3 bump(texture2d<float> t, float2 uv) { float3 b = t.sample(rep, uv).rgb * 2 - 1; return b; }
static float3 felt(float3 p, float3 n, float3 v, float2 uv, float edge, constant U &u, texture2d<float> noise, texture2d<float> wool, texture2d<float> woolN) {
    float weave = wool.sample(rep, uv / 0.19).g / 0.385, big = noise.sample(rep, p.xz * 0.7).r, nap = noise.sample(rep, float2(p.x * 0.6, p.z * 6)).g, nv = saturate(dot(n, v)); float3 b = bump(woolN, uv / 0.19);
    float3 base = u.cloth.rgb * mix(1.0, weave, 0.85) * (1 + 0.16 * (big - 0.5) + 0.07 * (nap - 0.5)); float3 t = abs(n.y) > 0.7 ? float3(1, 0, 0) : normalize(cross(float3(0, 1, 0), n)), w = cross(n, t); float3 m = normalize(n + (t * b.x + w * b.y) * 0.55);
    float3 c = lit(p, m, v, base, 0.9, 0.0, true, u) * edge; return c + (base * 0.7 + 0.02) * pow(1 - nv, 4.0) * (u.lamp.rgb * 0.35 + around(n, u)) * edge * 0.55;
}
fragment float4 thingF(VOut i [[stage_in]], constant U &u [[buffer(2)]], texture2d<float> noise [[texture(0)]], texture2d<float> digits [[texture(1)]], texture2d<float> art [[texture(2)]], texture2d<float> grain [[texture(3)]], texture2d<float> wool [[texture(4)]], texture2d<float> woolN [[texture(5)]], texture2d<float> hide [[texture(6)]], texture2d<float> hideN [[texture(7)]]) {
    float3 p = i.p, n = normalize(i.n), v = normalize(u.cam.xyz - p), c = i.c; int m = int(i.mat + 0.5); float nv = saturate(dot(n, v)), alpha = 1; float3 r = reflect(-v, n); float F = pow(1 - nv, 5.0);
    if (CUT && m == 1) {        // the cloth
        float d = hole(p.xz, u, 0), w = max(fwidth(d), 1e-5); alpha = saturate(d / w + 0.5); if (alpha <= 0) discard_fragment();
        float2 e = float2(u.table.x, u.table.y) - abs(p.xz); float edge = 1 - 0.62 * exp(-max(min(e.x, e.y) + 0.004, 0.0) * 38) - 0.10 * exp(-max(min(e.x, e.y), 0.0) * 9); edge *= mix(0.25, 1.0, smoothstep(0.0, 0.022, d));
        c = felt(p, n, v, p.xz, edge, u, noise, wool, woolN); float ln = saturate(0.0012 / max(fwidth(p.x), 0.0012)) * saturate(1.5 - abs(p.x + u.table.x / 2) / max(fwidth(p.x), 0.0012)) * 0.16, spot = smoothstep(0.0075, 0.0065, length(p.xz - float2(u.table.x / 2, 0))); c = mix(c, u.lamp.rgb * 0.55, ln * edge); c = mix(c, c * 0.12, spot * 0.85);
    } else if (CUT && m == 2) { // cushions
        { float d = hole(p.xz, u, 0.001), w = max(fwidth(d), 1e-5); alpha = saturate(d / w + 0.5); if (alpha <= 0) discard_fragment(); }
        bool longSide = abs(p.z) - u.table.y > abs(p.x) - u.table.x; float2 uv = longSide ? float2(p.x, p.z + p.y) : float2(p.z, p.x + p.y); float edge = n.y > 0.2 ? 1.0 : mix(0.22, 0.85, smoothstep(0.0, 0.036, p.y)); c = felt(p, n, v, uv, edge, u, noise, wool, woolN);
    } else if (CUT && m == 3) { // the wooden frame, with its inlays
        float d = hole(p.xz, u, 0.004), w = max(fwidth(d), 1e-5); if (p.y > 0.03) { alpha = saturate(d / w + 0.5); if (alpha <= 0) discard_fragment(); }
        float across = (abs(p.z) - u.table.y) - (abs(p.x) - u.table.x); bool longSide = across > 0; float2 g = longSide ? float2(p.x, p.z) : float2(p.z + 0.37, p.x); g.y += p.y * 1.0; float2 uv = u.wood.w > 0.5 ? float2(g.y * 1.7 + 0.13, g.x * 0.62) : float2(g.x * 0.9, g.y * 1.5 + 0.2);
        float3 base = pow(grain.sample(rep, uv).rgb, 1.0) * u.wood.rgb; float mitre = smoothstep(0.0011, 0.0004, abs(across)) * step(0.05, abs(p.x) - u.table.x); base *= 1 - 0.7 * mitre; float turnN = max(length(dfdx(n)), length(dfdy(n))), calm = saturate(1 - turnN * 2.5); float f0 = 0.045, rough = min(0.28 + turnN * 1.5, 0.9);
        if (n.y > 0.95 && p.y > 0.045) { float2 s = longSide ? float2(p.x, abs(p.z) - u.table.y - 0.112) : float2(p.z, abs(p.x) - u.table.x - 0.112); float st = u.table.x / 4, k = round(s.x / st); bool ok = longSide ? (abs(k) >= 1 && abs(k) <= 3) : abs(k) <= 1; float q = abs(s.x - k * st) / 0.0065 + abs(s.y) / 0.0125, w = min(fwidth(q), 0.6); if (ok && q < 2) { float shell = noise.sample(rep, p.xz * 21).g; base = mix(base, u.trim.rgb * 0.25, smoothstep(1.28 + w, 1.28, q)); base = mix(base, float3(0.74, 0.76, 0.74) * (0.75 + 0.45 * shell) + float3(0.10, 0.02, 0.10) * (shell - 0.5), smoothstep(1.0 + w, 1.0, q)); } }
        float under = p.y < 0.0 ? mix(0.45, 1.0, smoothstep(-0.24, 0.0, p.y)) : 1; c = lit(p, n, v, base, rough, 0.04, true, u) * under; float3 e = sees(p + n * 0.001, r, 2.2 + turnN * 6, -1, u, art); float Fe = pow(1 - max(nv, 0.12), 5.0) * calm; c += min(e, mix(0.4, 6.0, calm)) * (f0 + (1 - f0) * Fe * 0.8) * under;
    } else if (m == 4) {        // metal
        c = i.c * min(sees(p + n * 0.001, r, 2.5, -2, u, art), 6.0) * (0.8 + 0.2 * F) + i.c * around(n, u) * 0.1;
    } else if (CUT && m == 5) { // leather pockets
        if (p.y > -0.001 && abs(p.x) < u.table.x + 0.047 && abs(p.z) < u.table.y + 0.047) discard_fragment(); float2 uv = i.uv; float3 b = bump(hideN, uv); float3 t = normalize(cross(float3(0, 1, 0.01), n)), k = cross(n, t); float3 q = normalize(n + (t * b.x + k * b.y) * 0.8); float3 base = hide.sample(rep, uv).rgb * u.trim.rgb * 0.55; float deep = saturate(1 + p.y * 11);
        c = lit(p, q, v, base, 0.62, 0.03, p.y > 0, u) * (p.y > 0.03 ? 1.0 : deep * 0.55) + min(sees(p + n * 0.001, reflect(-v, q), 4, -2, u, art), 4.0) * (0.03 + 0.3 * F) * (p.y > 0.03 ? 1.0 : 0.0);
    } else if (m == 8) { c = i.c * i.more.y; }
    else if (m == 9) {          // a ball
        int k = int(i.more.z + 0.5); float3 l = normalize(i.local), ivory = float3(0.80, 0.755, 0.64), base = i.c; float w = fwidth(l.y) + 0.002;
        if (k == 0) { float a = max(max(abs(l.x), abs(l.y)), abs(l.z)); base = mix(ivory * 1.05, float3(0.55, 0.02, 0.02), smoothstep(0.9885 - w * 0.15, 0.9905 + w * 0.15, a)); }
        else { if (k > 8) base = mix(ivory, base, smoothstep(0.56 + w, 0.56 - w, abs(l.y))); float2 q = float2(l.x * sign(l.z), l.y); float d = length(q); if (abs(l.z) > 0.5) { base = mix(base, ivory, smoothstep(0.42 + w, 0.42 - w, d)); float2 t = q / 0.38 * float2(0.5, -0.5) + 0.5; if (all(t > 0.0) && all(t < 1.0)) { float2 cell = float2(k % 4, k / 4); base = mix(base, float3(0.015), digits.sample(clip, (cell + t) / 4).r); } } }
        c = lit(p, n, v, base, 0.3, 0.0, true, u); float low = saturate(1 - p.y * 5) * step(-0.01, p.y); c += base * u.cloth.rgb * u.lamp.rgb * saturate(-n.y * 0.75 + 0.25) * 0.75 * low; c += sees(p, r, 1.0, int(i.more.w + 0.5), u, art) * (0.042 + 0.958 * F * 0.9); if (p.y < 0) c *= saturate(1 + p.y * 9);
    } else if (m == 10) {       // varnish: cues, legs
        float g = noise.sample(rep, float2(i.local.x * 40 + i.local.z * 40, i.local.y * 1.5)).g; float3 base = i.c * (0.88 + 0.24 * g); c = lit(p, n, v, base, 0.3, 0.04, false, u) + min(sees(p + n * 0.002, r, 2.0, -2, u, art), 8.0) * (0.04 + 0.7 * F); if (p.y < -0.1) c *= 0.55;
    } else if (m == 13) {       // a post on a trick table
        c = lit(p, n, v, float3(0.02), 0.25, 0.04, false, u) + sees(p + n * 0.001, r, 1.5, -2, u, art) * (0.05 + 0.8 * F); float band = smoothstep(0.011, 0.009, abs(p.y - 0.05)); c = mix(c, u.trim.rgb * min(sees(p + n * 0.001, r, 2.5, -2, u, art), 6.0) + u.trim.rgb * i.more.y * 3, band);
    } else c = lit(p, n, v, i.c, 0.75, 0.02, false, u);
    return float4(max(c, 0.0), alpha);
}
struct Back { float4 at [[position]]; float3 d; };
vertex Back backV(uint i [[vertex_id]], constant U &u [[buffer(2)]]) { float2 q = float2((i << 1) & 2, i & 2) * 2 - 1; return { float4(q, 0, 1), u.fwd.xyz + u.right.xyz * q.x * u.right.w + u.up.xyz * q.y * u.up.w }; }
fragment float4 backF(Back i [[stage_in]], constant U &u [[buffer(2)]], texture2d<float> art [[texture(2)]]) { float s; return float4(min(room(u.cam.xyz, normalize(i.d), 0, u, art, s), 30.0), 1); }
/// Aiming lines and marks on the cloth, and things that glow.
fragment float4 lineF(VOut i [[stage_in]]) { float e = 1 - abs(i.uv.x * 2 - 1), a = i.mat > 13.5 ? smoothstep(0.0, 1.0, 1 - length(i.uv * 2 - 1)) : smoothstep(0.0, max(fwidth(e) * 1.5, 0.02), e); a *= i.more.y > 0 ? i.more.y : i.uv.y; return float4(i.c * a, a * i.more.z); }

struct Full { float4 at [[position]]; float2 uv; };
vertex Full fullV(uint i [[vertex_id]]) { float2 q = float2((i << 1) & 2, i & 2); return { float4(q * 2 - 1, 0, 1), float2(q.x, 1 - q.y) }; }
static float beyond(float z, constant U &u, float focus) { float D = u.fwd.w / max(z, 1e-5); return smoothstep(3.3, 4.6, D); }
/// Only what is far away goes into the blurred copy, so the table never glows into the room.
fragment float4 smallF(Full i [[stage_in]], constant U &u [[buffer(2)]], constant float4 &fx [[buffer(3)]], texture2d<float> t [[texture(0)]], depth2d<float> z [[texture(1)]]) { float2 s = 1.0 / float2(t.get_width(), t.get_height()); float4 c = 0; for (int k = 0; k < 4; k++) { float2 q = i.uv + s * float2(k & 1 ? 1 : -1, k & 2 ? 1 : -1); float w = beyond(z.sample(clip, q), u, fx.x) + 0.0005; c += float4(min(t.sample(clip, q).rgb, 20.0) * w, w); } return c / 4; }
fragment float4 brightF(Full i [[stage_in]], texture2d<float> t [[texture(0)]]) { float2 s = 1.0 / float2(t.get_width(), t.get_height()); float3 c = 0; for (int k = 0; k < 4; k++) { float3 x = min(t.sample(clip, i.uv + s * float2(k & 1 ? 1 : -1, k & 2 ? 1 : -1)).rgb, 24.0); c += x * smoothstep(1.2, 4.0, max(x.r, max(x.g, x.b))); } return float4(c / 4, 1); }
static float3 film(float3 c) { const float3x3 a = float3x3(float3(0.59719, 0.07600, 0.02840), float3(0.35458, 0.90834, 0.13383), float3(0.04823, 0.01566, 0.83777)), b = float3x3(float3(1.60475, -0.10208, -0.00327), float3(-0.53108, 1.10813, -0.07276), float3(-0.07367, -0.00605, 1.07602)); c = a * c; c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081); return saturate(b * c); }
fragment float4 finishF(Full i [[stage_in]], constant U &u [[buffer(2)]], constant float4 &fx [[buffer(3)]], texture2d<float> t [[texture(0)]], texture2d<float> soft [[texture(1)]], texture2d<float> wide [[texture(2)]], depth2d<float> z [[texture(3)]]) {
    float2 uv = i.uv, o = uv - 0.5; float3 c = t.sample(clip, uv).rgb; float far = beyond(z.sample(clip, uv), u, fx.x); float4 b = soft.sample(clip, uv); c = mix(c, b.rgb / max(b.a, 1e-4), far * fx.z); c += wide.sample(clip, uv).rgb * 0.09;
    c = film(c * u.lamp.w * 1.7 * (1 - 0.75 * dot(o, o))); c = mix(12.92 * c, 1.055 * pow(max(c, 1e-5), 1 / 2.4) - 0.055, step(0.0031308, c)); c += (hash(i.at.xy + fract(u.cam.w) * 90) - 0.5) * 0.010; return float4(c, 1);
}
