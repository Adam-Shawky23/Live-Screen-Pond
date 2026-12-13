let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms { float2 size; float time; float scale; float4 ripples[6]; int rippleCount; float dark; int spotCount; float4 spots[3]; };
struct FishIn { float2 pos; float heading; float length; float swim; float bend; float kind; float seed; float roll; float hip; float lift; float stand; float mouth; float2 arms; };
struct PadIn { float2 pos; float radius; float angle; float flower; float pad; };

float hash1(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float2 hash2(float2 p) { float n = hash1(p); return float2(n, hash1(p + n + 17.1)); }
float noise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(hash1(i), hash1(i + float2(1,0)), f.x), mix(hash1(i + float2(0,1)), hash1(i + float2(1,1)), f.x), f.y);
}
// Distance to the nearest cell edge: gives the bright web of light on a pool floor.
float web(float2 p, float t) {
    float2 n = floor(p), f = fract(p); float a = 8, b = 8;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        float2 g = float2(x, y), o = 0.5 + 0.42 * sin(t + 6.2831 * hash2(n + g));
        float d = length(g + o - f);
        if (d < a) { b = a; a = d; } else if (d < b) b = d;
    }
    return b - a;
}
float caustic(float2 p, float t) {
    float2 q = p / 150.0;
    q += 0.22 * float2(noise(q * 1.7 + t * 0.12), noise(q * 1.7 + 9 - t * 0.10));
    float e1 = web(q, t * 0.45), e2 = web(q * 1.35 + 4.2, t * 0.38 + 2);
    return 0.75 * exp(-e1 * 17) + 0.30 * exp(-e2 * 13);
}
// Ripples: xy = how far the view is bent, z = brightness of the ring.
float3 rippleAt(float2 p, constant Uniforms& u) {
    float3 r = 0;
    for (int i = 0; i < u.rippleCount; i++) {
        float2 d = p - u.ripples[i].zw; float l = max(length(d), 1.0);
        float age = u.ripples[i].x, s = u.ripples[i].y, life = 1 - age / 2.2;
        float x = l - (14 + age * 170);
        float band = exp(-x * x / 260.0) * life * life * s;
        r.xy += d / l * sin(x * 0.16) * band * 9; r.z += exp(-x * x / 14.0) * life * life * s;
    }
    return r;
}

struct Full { float4 position [[position]]; float2 uv; };
vertex Full fullVertex(uint i [[vertex_id]]) {
    float2 p = float2((i << 1) & 2, i & 2); Full o;
    o.position = float4(p * float2(2, -2) + float2(-1, 1), 0, 1); o.uv = p; return o;
}
fragment float4 waterFragment(Full in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = in.uv * u.size; float3 r = rippleAt(p, u); p += r.xy; float t = u.time;
    float depth = noise(p / 520 + t * 0.02) * 0.6 + noise(p / 210 - t * 0.03) * 0.4;
    float3 c = mix(float3(0.16, 0.60, 0.76), float3(0.42, 0.83, 0.91), depth);
    float beam = noise(float2(dot(p, float2(0.8, 0.6)) / 190 + t * 0.05, dot(p, float2(-0.6, 0.8)) / 1100));
    c = mix(c, float3(0.10, 0.48, 0.67), smoothstep(0.55, 0.95, beam) * 0.35);
    c = mix(c, c * float3(0.46, 0.60, 0.70), u.dark);   // deeper blue at night, so lit fish stand out
    c += float3(0.72, 0.86, 0.84) * caustic(p, t) * mix(0.50, 0.26, u.dark);
    return float4(c, 1);
}
fragment float4 copyFragment(Full in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear);
    float3 c = tex.sample(s, in.uv).rgb + rippleAt(in.uv * u.size, u).z * 0.8;
    return float4(c, 1);
}

struct FishOut { float4 position [[position]]; float2 q; float2 world; float kind [[flat]]; float seed [[flat]]; float shadow [[flat]]; float swim [[flat]]; float px [[flat]]; float roll [[flat]]; float stand [[flat]]; float mouth [[flat]]; float2 arms [[flat]]; };
constant int SEG = 28;
// Sideways shift of the spine at x, and its slope.
float2 bodyCurve(float x, FishIn f) {
    float back = clamp(0.38 - x, 0.0, 1.1), swim = 1 - 0.8 * f.stand, p = f.swim - back * 4.2;
    float off = swim * (0.09775 * back * back * sin(p) + 0.006 * sin(f.swim)) - f.bend * back * back * 0.34;
    float slope = -(swim * 0.09775 * (2 * back * sin(p) - 4.2 * back * back * cos(p)) - f.bend * back * 0.68);
    // Hips: swing one way while head and tail go the other.
    off += f.hip * 0.15 * cos(5.2 * (x + 0.10)); slope -= f.hip * 0.15 * 5.2 * sin(5.2 * (x + 0.10));
    return float2(off, slope);
}
vertex FishOut fishVertex(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]],
                          constant FishIn* fish [[buffer(1)]], constant float& shadow [[buffer(2)]]) {
    FishIn f = fish[i]; FishOut o;
    float x = mix(-0.64, 0.48, float(v / 2) / SEG), y = (v & 1) ? 1 : -1;
    y *= 0.17 + 0.13 * smoothstep(-0.08, 0.04, x) * (1 - smoothstep(0.28, 0.38, x)) + f.stand * 0.17 * smoothstep(0.04, 0.12, x) * (1 - smoothstep(0.36, 0.44, x));   // wide only at the fins, so tight bends don't fold over
    f.swim = mix(f.swim, 0.6, smoothstep(0.0, 0.6, f.roll));
    float2 curve = bodyCurve(x, f);
    curve.x -= f.stand * bodyCurve(-0.60, f).x;   // feet stay planted
    float off = curve.x, slope = curve.y;
    float2 n = normalize(float2(-slope, 1));
    float2 local = float2(x, off) + n * y;
    local.y *= mix(1.0, 0.35, sin(saturate(f.roll) * 3.14159));   // narrow while rolling over
    local *= f.length * (1 + 0.50 * f.lift) * (1 + 0.35 * f.stand);
    float c = cos(f.heading), s = sin(f.heading);
    float2 w = f.pos + float2(local.x * c - local.y * s, local.x * s + local.y * c) + shadow * float2(9, 16) * (1 + 2.6 * max(0.0, f.lift));
    o.position = float4(w / u.size * float2(2, -2) + float2(-1, 1), 0, 1);
    o.q = float2(x, y); o.world = w; o.kind = f.kind; o.seed = f.seed; o.shadow = shadow; o.swim = f.swim; o.px = 1.0 / (f.length * u.scale); o.roll = f.roll; o.stand = f.stand; o.arms = f.arms; o.mouth = f.mouth;
    return o;
}
float ellipseD(float2 p, float2 c, float2 r, float a) {
    p -= c; p = float2(p.x * cos(a) + p.y * sin(a), -p.x * sin(a) + p.y * cos(a));
    float k = length(p / r); return (k - 1) * min(r.x, r.y);
}
float bodyWidth(float x) {
    float front = 0.112 * sqrt(saturate(1 - pow(max(0.0, (x - 0.14) / 0.29), 2.4)));
    float rear = mix(0.022, 0.112, smoothstep(-0.36, 0.14, x));
    return x > 0.14 ? front : rear;
}
fragment float4 fishFragment(FishOut in [[stage_in]], constant Uniforms& u [[buffer(0)]],
                             texture2d<float> jacket [[texture(0)]]) {
    float2 q = in.q; float av = abs(q.y), aa = max(in.px * 1.2, in.shadow * 0.030);
    float w = bodyWidth(q.x);
    float body = (1 - smoothstep(-aa, aa, av - w)) * smoothstep(-0.37, -0.34, q.x) * (1 - smoothstep(0.425, 0.435, q.x));
    // Tail: two lobes that widen towards the end.
    float tx = saturate((-0.30 - q.x) / 0.31);
    float tw = mix(0.018, 0.125, pow(tx, 0.85)), fork = 0.61 - 0.17 * (1 - smoothstep(0.0, 0.11, av));
    float tail = (1 - smoothstep(-aa, aa, av - tw)) * step(q.x, -0.30) * smoothstep(-fork - aa, -fork + aa, q.x);
    float flap = 0.10 * sin(in.swim * 0.5);
    float2 m = float2(q.x, av);
    float arm = 2.25 + flap * (1 - in.stand) + (q.y < 0 ? in.arms.x : in.arms.y);   // front fins turn at the shoulder
    float fins = 1 - smoothstep(-aa, aa, ellipseD(m, float2(0.203, 0.079) + float2(cos(arm), sin(arm)) * (0.085 + 0.025 * in.stand), float2(0.105 + 0.02 * in.stand, 0.046), arm));
    fins = max(fins, 1 - smoothstep(-aa, aa, ellipseD(m, float2(-0.115, 0.088), float2(0.062, 0.024), 2.45 + flap)));
    float soft = max(tail, fins) * (1 - body);
    if (in.shadow > 0.5) { float a = max(body, soft * 0.6) * 0.26 * (1 - in.stand); return float4(float3(0.0, 0.16, 0.28) * a, a); }

    float n1 = noise(float2(q.x * 7.5, q.y * 6.0) + in.seed * 3.1), n2 = noise(float2(q.x * 10, q.y * 9) + in.seed * 7.7 + 40);
    float3 white = float3(0.98, 0.965, 0.94), red = float3(0.90, 0.20, 0.09), ink = float3(0.09, 0.09, 0.11);
    float3 gold = float3(0.97, 0.70, 0.13), orange = float3(0.95, 0.42, 0.08), copper = float3(0.60, 0.31, 0.17);
    float p1 = smoothstep(0.50, 0.56, n1), p2 = smoothstep(0.60, 0.66, n2);
    float3 c, fin; int k = int(in.kind);
    if (k == 0)      { c = mix(white, red, p1); fin = white; }
    else if (k == 1) { c = mix(gold, float3(1, 0.83, 0.36), p1 * 0.6); fin = float3(1, 0.80, 0.36); }
    else if (k == 2) { c = mix(mix(white, red, p1), ink, p2); fin = white; }
    else if (k == 3) { c = mix(orange, float3(1, 0.60, 0.20), p1 * 0.7); fin = float3(1, 0.62, 0.28); }
    else if (k == 4) { c = mix(ink, gold, smoothstep(0.54, 0.60, n1)); fin = mix(ink, gold, 0.25); }
    else             { c = mix(copper, float3(0.80, 0.50, 0.30), p1 * 0.6); fin = float3(0.74, 0.47, 0.31); }

    float up = step(0.5, in.roll);   // belly showing
    c = mix(c, mix(float3(0.99, 0.93, 0.88), c, smoothstep(0.55, 1.0, av / max(w, 0.001)) * 0.65), up);
    float side = av / max(w, 0.001);
    c *= mix(1.04, 0.66, smoothstep(0.35, 1.0, side));
    float2 sc = float2(q.x * 46, q.y * 46); sc.y += 0.5 * fmod(abs(floor(sc.x)), 2.0);   // scales
    float scale = smoothstep(0.30, 0.52, length(fract(sc) - 0.5));
    c *= 1 - 0.10 * (1 - up) * scale * (1 - smoothstep(0.20, 0.27, q.x));
    c = mix(c, c * 0.78, (1 - up) * (1 - smoothstep(0.006, 0.014, av)) * smoothstep(-0.20, -0.16, q.x) * (1 - smoothstep(0.12, 0.18, q.x)));  // back fin
    c += 0.16 * exp(-pow((q.y + 0.026) / 0.018, 2)) * smoothstep(-0.3, 0.1, q.x);                                              // wet shine
    float eye = 1 - smoothstep(0.011, 0.011 + aa * 1.5, length(m - float2(0.335, 0.070)));
    float2 xp = abs(m - float2(0.300, 0.046));   // cartoon X eyes while it plays dead
    float cross = (1 - smoothstep(0.0055, 0.0055 + aa * 1.5, abs(xp.x - xp.y) * 0.707)) * step(max(xp.x, xp.y), 0.020);
    c = mix(c, float3(0.03), mix(eye, cross, up));
    fin *= 0.86 + 0.14 * sin(atan2(av - 0.02, q.x - 0.22) * 34);   // fin rays
    // Standing, it shows a paler belly and a mouth to the front.
    float front = in.stand;
    if (front > 0) {
        c = mix(c, float3(1.0, 0.95, 0.88), front * 0.55 * (1 - smoothstep(0.35, 0.85, side)) * (1 - smoothstep(0.30, 0.36, q.x)));
        float open = in.mouth, lip = ellipseD(q, float2(0.268, 0), float2(0.010 + 0.020 * open, 0.030 - 0.006 * open), 0);
        c = mix(c, float3(0.62, 0.16, 0.10), front * (1 - smoothstep(0.004, 0.004 + aa * 1.5, lip)));
        c = mix(c, float3(0.22, 0.03, 0.05), front * (1 - smoothstep(-aa, aa, lip + 0.002)));
    }
    if (in.stand > 0) {   // sleeves
        float2 d = m - float2(0.203, 0.079); float along = d.x * cos(arm) + d.y * sin(arm);
        fin = mix(fin, float3(0.13, 0.13, 0.16), (1 - smoothstep(0.128, 0.134, along)) * in.stand * step(0.0, q.x));
    }
    float3 col = mix(fin, c, body);
    col *= float3(0.93, 0.99, 1.0);
    col += caustic(in.world, u.time) * 0.16;
    float a = max(body, soft * mix(0.74, 0.92, in.stand));
    float4 out = float4(col * a, a);
    if (in.stand > 0) {
        constexpr sampler s(filter::linear);
        float4 w = jacket.sample(s, float2((q.y + 0.30) / 0.60, (0.48 - q.x) / 1.12)) * in.stand * step(abs(q.y), 0.30);
        out = w + out * (1 - w.a);
    }
    return out;
}

struct PadOut { float4 position [[position]]; float2 q; float flower [[flat]]; float shadow [[flat]]; float px [[flat]]; };
vertex PadOut padVertex(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]],
                        constant PadIn* pads [[buffer(1)]], constant float& shadow [[buffer(2)]]) {
    PadIn d = pads[i]; PadOut o;
    float2 q = float2((v & 1) ? 1.25 : -1.25, (v & 2) ? 1.25 : -1.25);
    float c = cos(d.angle), s = sin(d.angle);
    float2 w = d.pos + float2(q.x * c - q.y * s, q.x * s + q.y * c) * d.radius + shadow * float2(7, 12);
    o.position = float4(w / u.size * float2(2, -2) + float2(-1, 1), 0, 1);
    o.q = q; o.flower = d.flower; o.shadow = shadow; o.px = 1.0 / (d.radius * u.scale); return o;
}
fragment float4 padFragment(PadOut in [[stage_in]]) {
    float r = length(in.q), a = atan2(in.q.y, in.q.x), aa = max(in.px * 1.2, in.shadow * 0.10);
    float edge = 0.97 + 0.012 * sin(a * 9) + 0.01 * sin(a * 5 + 1);
    float notch = smoothstep(-aa, aa, abs(a) * r - 0.05 - 0.17 * r);
    float m = (1 - smoothstep(edge - aa, edge + aa, r)) * (r < 0.08 ? 1.0 : notch);
    if (in.shadow > 0.5) { m *= 0.30; return float4(float3(0, 0.15, 0.25) * m, m); }
    float vein = pow(abs(cos(a * 8)), 60.0) * smoothstep(0.05, 0.2, r) * (1 - smoothstep(0.8, 0.95, r));
    float3 c = mix(float3(0.34, 0.60, 0.20), float3(0.16, 0.43, 0.16), smoothstep(0.1, 0.95, r) + 0.18 * noise(in.q * 5));
    c = mix(c, float3(0.55, 0.76, 0.36), vein * 0.55);
    c = mix(c, float3(0.46, 0.52, 0.20), smoothstep(edge - 0.07, edge, r) * 0.7);
    if (in.flower > 0.5) {
        float2 p = in.q - float2(-0.12, 0.16); float l = length(p), b = atan2(p.y, p.x);
        for (int i = 0; i < 3; i++) {
            float R = 0.52 - 0.14 * i, petal = R * (0.62 + 0.38 * pow(abs(cos(b * 4 + i * 0.8)), 0.7));
            float f = 1 - smoothstep(petal - aa, petal + aa, l);
            float3 pc = mix(float3(1.0, 0.90, 0.94), float3(0.93, 0.45, 0.63), saturate(l / R)) * (0.90 + 0.05 * i);
            c = mix(c, pc, f);
        }
        c = mix(c, float3(0.99, 0.80, 0.26), 1 - smoothstep(0.10, 0.10 + aa, l));
        m = max(m, 1 - smoothstep(0.3, 0.3 + aa, l));
    }
    return float4(c * m, m);
}

vertex Full pictureVertex(uint v [[vertex_id]], constant Uniforms& u [[buffer(0)]], constant float4& box [[buffer(1)]]) {
    float2 q = float2(v & 1, v >> 1); Full o;
    o.position = float4((box.xy + q * box.zw) / u.size * float2(2, -2) + float2(-1, 1), 0, 1); o.uv = q; return o;
}
fragment float4 pictureFragment(Full in [[stage_in]], texture2d<float> tex [[texture(0)]], constant float& alpha [[buffer(1)]]) {
    constexpr sampler s(filter::linear);
    return tex.sample(s, in.uv) * alpha;
}

// The dark and the spotlights, laid over everything: result = added glow + picture * alpha.
fragment float4 lightFragment(Full in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = in.uv * u.size, v = in.uv - 0.5;
    float lit = 0.17 * (1 - 1.1 * dot(v, v)), haze = 0;
    for (int i = 0; i < u.spotCount; i++) {
        float4 s = u.spots[i]; float d = length(p - s.xy) / s.z;
        lit += s.w * (0.92 * (1 - smoothstep(0.30, 1.12, d)) + 0.14 * exp(-d * d * 0.5));
        // The beam, coming from lamps above the top edge
        float2 from = float2(mix(u.size.x * 0.5, s.x, 0.45), -0.16 * u.size.y), axis = s.xy - from;
        float h = dot(p - from, axis) / dot(axis, axis), off = length(p - from - axis * h), w = mix(0.10, 0.96, saturate(h)) * s.z;
        float dust = 0.75 + 0.25 * noise(p / 60 + float2(u.time * 0.15, -u.time * 0.1));
        haze += s.w * (1 - smoothstep(w * 0.35, w, off)) * (1 - smoothstep(0.80, 1.05, h)) * (0.14 - 0.06 * saturate(h)) * dust;
        haze += s.w * 0.085 * (1 - smoothstep(0.0, 1.1, d));
    }
    float3 glow = float3(0.004, 0.012, 0.032) + float3(1.0, 0.88, 0.70) * haze + (hash1(in.position.xy) - 0.5) / 255;
    return float4(glow * u.dark, mix(1.0, min(lit, 1.06), u.dark));
}
"""
