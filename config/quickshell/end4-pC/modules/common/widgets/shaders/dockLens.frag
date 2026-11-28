#version 440
// Dock Liquid Glass — port of MacShell's dockglass.frag onto end-4's uniform
// block so FrostedGlass.qml can swap it in without a second QML path.
//
// What makes the Dock read as macOS Tahoe glass (and differs from the shared
// liquidLens.frag):
//   * clear glass: no heavy smoked inner edge, only a faint absorption
//   * ADAPTIVE tint: bright backdrops get more tint so icons stay legible,
//     dark backdrops get less — instead of one flat amount
//   * crisp ~1 px specular line on the top (+18%) and bottom (+30%) edges,
//     fading around the corners, only a whisper on the straight sides
//   * a dark hairline along the left/right sides (MacShell draws it with a QML
//     Canvas because its shader draws nothing outside the glass; here it is
//     drawn just inside the edge, which reads the same at this thickness)
//   * slight vertical lens magnification, like the real Dock slab
//   * no drop shadow (MacShell passes shadowAmt 0 for the Dock)
//
// Uniform mapping (identical block to liquidLens.frag on purpose):
//   rimWidth  -> bezel width      (26, further clamped to 36% of the height)
//   pull      -> refraction depth (30)
//   split     -> chromatic split  (0.06)
//   haze      -> residual blur px (the real blur is the MultiEffect pre-pass)
//   vividness -> backdrop saturation
//   sheen     -> edge-light strength (0.09 = MacShell's 0.45 * 0.20)
//   wash.a    -> tint amount; wash.rgb is ignored: the Dock uses MacShell's
//                neutral white/near-black tint, not the theme primary
//   edge/flares/hangs -> shape only (hug mode), no rim on the hugging side

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    vec4 radii;
    vec4 wash;
    float qt_Opacity;
    vec2 size;
    float rimWidth;
    float pull;
    float split;
    float haze;
    float vividness;
    float sheen;
    vec2 flares;
    vec2 hangs;
    float edge;
    float dark;
    vec2 srcSize;
    vec2 srcOffset;
};

layout(binding = 1) uniform sampler2D backdrop;

// ───────────────────────────── shape ─────────────────────────────

float roundedDist(vec2 p, vec2 half_, vec4 radii) {
    float r = p.x > 0.0 ? (p.y > 0.0 ? radii.z : radii.y) : (p.y > 0.0 ? radii.w : radii.x);
    r = min(r, min(half_.x, half_.y));
    vec2 q = abs(p) - half_ + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

float boxDist(vec2 p, vec2 half_) {
    vec2 q = abs(p) - half_;
    return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0)));
}

float filletDist(vec2 p, float s, vec2 center, vec2 boxCenter, vec2 boxHalf) {
    return max(boxDist(p - boxCenter, boxHalf), -(length(p - center) - s));
}

// Same shape as liquidLens.frag: rounded rect plus the flares/hangs the bar
// and the hugging dock use to merge into the screen edge.
float shapeDist(vec2 p) {
    vec2 q = p + size * 0.5;
    float hang = max(hangs.x, hangs.y);
    bool vert = edge > 1.5;
    float along = vert ? size.y : size.x;
    float depth = (vert ? size.x : size.y) - hang;

    float u = vert ? q.y : q.x;
    float v = edge < 0.5 ? q.y : edge < 1.5 ? size.y - q.y : edge < 2.5 ? q.x : size.x - q.x;

    vec2 lo = edge < 0.5 ? vec2(flares.x, 0.0)
        : edge < 1.5 ? vec2(flares.x, size.y - depth)
        : edge < 2.5 ? vec2(0.0, flares.x)
        : vec2(size.x - depth, flares.x);
    vec2 hi = edge < 0.5 ? vec2(along - flares.y, depth)
        : edge < 1.5 ? vec2(along - flares.y, size.y)
        : edge < 2.5 ? vec2(depth, along - flares.y)
        : vec2(size.x, along - flares.y);
    float d = roundedDist(q - (lo + hi) * 0.5, (hi - lo) * 0.5, radii);

    if (flares.x > 0.0) d = min(d, filletDist(vec2(u, v), flares.x, vec2(0.0, flares.x), vec2(flares.x, flares.x * 0.5), vec2(flares.x, flares.x * 0.5)));
    if (flares.y > 0.0) d = min(d, filletDist(vec2(along - u, v), flares.y, vec2(0.0, flares.y), vec2(flares.y, flares.y * 0.5), vec2(flares.y, flares.y * 0.5)));
    if (hangs.x > 0.0) d = min(d, filletDist(vec2(u, v - depth), hangs.x, vec2(hangs.x), vec2(hangs.x * 0.5, 0.0), vec2(hangs.x * 0.5, hangs.x)));
    if (hangs.y > 0.0) d = min(d, filletDist(vec2(along - u, v - depth), hangs.y, vec2(hangs.y), vec2(hangs.y * 0.5, 0.0), vec2(hangs.y * 0.5, hangs.y)));
    return d;
}

// ───────────────────────────── noise ─────────────────────────────

float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// ─────────────────────────── backdrop blur ───────────────────────────

const int TAPS = 16;
const float GOLDEN = 2.39996323;
const float GRAIN = 0.009;      // MacShell: glassGrain 0.03 * 0.3, quieter on the Dock
const float MAGNIFY = 0.08;     // vertical lens magnification of the slab

vec4 backdropLod(vec2 pItem, float lod) {
    vec2 uv = (pItem + size * 0.5 + srcOffset) / max(srcSize, vec2(1.0));
    return textureLod(backdrop, clamp(uv, vec2(0.002), vec2(0.998)), lod);
}

vec4 blurredDisp(vec2 pItem, vec2 disp, float disperse, float rad) {
    float R = max(rad, 0.5) * 1.5;
    float gap = R * sqrt(3.14159265 / float(TAPS));
    float lod = clamp(log2(max(gap, 1.0)) + 0.35, 0.0, 6.0);
    float rot = ign(gl_FragCoord.xy) * 6.2831853;
    vec4 acc = vec4(0.0);
    float wsum = 0.0;
    for (int i = 0; i < TAPS; ++i) {
        float fi = float(i) + 0.5;
        float r = sqrt(fi / float(TAPS));
        float a = fi * GOLDEN + rot;
        float w = exp(-2.2 * r * r);
        vec2 o = vec2(cos(a), sin(a)) * r * R;
        vec4 c;
        c.r = backdropLod(pItem + o + disp * (1.0 + disperse), lod).r;
        c.g = backdropLod(pItem + o + disp, lod).g;
        c.b = backdropLod(pItem + o + disp * (1.0 - disperse), lod).b;
        acc += c * w;
        wsum += w;
    }
    return vec4(acc.rgb / wsum, 1.0);
}

// ───────────────────────────── main ─────────────────────────────

void main() {
    vec2 p = qt_TexCoord0 * size - size * 0.5;
    float sd = shapeDist(p);
    float cover = clamp(0.5 - sd, 0.0, 1.0);
    if (cover <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    float t = max(-sd, 0.0);

    vec2 e = vec2(0.8, 0.0);
    vec2 g = vec2(
        shapeDist(p + e.xy) - shapeDist(p - e.xy),
        shapeDist(p + e.yx) - shapeDist(p - e.yx));
    g = length(g) > 1e-4 ? normalize(g) : vec2(0.0, -1.0);

    // ── convex squircle bezel -> surface normal ──
    float bezel0 = clamp(min(rimWidth, min(size.x, size.y) * 0.36), 1.0, 64.0);
    float bz = bezel0 * 1.45;
    float u = clamp(t / bz, 0.0, 1.0);
    float om = 1.0 - u;
    float om4 = om * om * om * om;
    float slope = min((om * om * om) / pow(max(1.0 - om4, 1e-3), 0.75), 7.0);
    vec3 n = normalize(vec3(g * slope, 1.0));

    // ── refraction: glass n≈1.5, ray enters straight down ──
    vec3 rd = refract(vec3(0.0, 0.0, -1.0), n, 1.0 / 1.5);
    vec2 disp = rd.xy / max(-rd.z, 0.2) * pull * 1.35;

    // the slab is a lens: the backdrop is stretched a little vertically
    vec2 ps = vec2(p.x, p.y * (1.0 - MAGNIFY * 1.5));

    float rad = haze * mix(0.45, 1.0, smoothstep(0.0, bz, t));
    vec3 col = blurredDisp(ps, disp, split * 0.6, rad).rgb;

    // ── vibrancy, then the ADAPTIVE tint ──
    float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = mix(vec3(l), col, vividness);
    float lw = smoothstep(0.30, 0.80, l);
    float adapt = mix(0.78, 1.28, mix(1.0 - lw, lw, dark));
    vec3 tintC = mix(vec3(1.0), vec3(0.09, 0.09, 0.10), dark);
    // The Dock always keeps a base tint, the theme wash only adds on top of
    // it: with tint "transparent" the Dock still reads as MacShell glass
    // instead of going fully clear. 0.40 (was 0.22) so the Dock stays dark
    // over a bright wallpaper instead of turning into a light grey slab —
    // raise toward 0.5 for a more solid slab, lower for more transparency.
    float tintA = max(wash.a, 0.40);
    col = mix(col, tintC, clamp(tintA * adapt, 0.0, 1.0));
    col += mix(0.055, 0.020, dark);

    // ── depth: soft light from above, no smoked inner edge ──
    float ty = clamp((p.y + size.y * 0.5) / size.y, 0.0, 1.0);
    col += (1.0 - ty) * mix(0.040, 0.034, dark);

    // ── edge light, measured from the real macOS Dock ──
    vec3 rimCol = clamp(col * 1.2, 0.0, 1.0);
    float rs = clamp(sheen * 11.111111, 0.0, 3.0);
    float aY = pow(abs(g.y), 1.5);                       // 0 on the sides, 1 top/bottom
    float wT = smoothstep(-0.3, 0.3, -g.y);              // 1 on the top
    float lineA = 0.025 + aY * mix(0.275, 0.155, wT);
    float poolA = aY * mix(0.10, 0.055, wT);
    float kk = (t - 0.7) / 0.55;
    float fE = (lineA * exp(-(kk * kk)) + poolA * exp(-t / mix(3.0, 4.5, wT))) * rs;
    col = col * (1.0 + fE) + vec3(fE * 0.10);

    // ── dark hairline on the straight left / right sides ──
    float side = 1.0 - smoothstep(0.0, 0.45, abs(g.y));
    float hl = exp(-pow((t - 0.9) / 0.85, 2.0));
    float hairA = (dark > 0.5 ? 0.14 : 0.12) * side * hl;
    col *= 1.0 - hairA;

    // ── fine triangular grain ──
    float gn = hash12(gl_FragCoord.xy) + hash12(gl_FragCoord.xy * 1.7 + 17.0) - 1.0;
    col += gn * GRAIN;

    col = clamp(col, 0.0, 1.0);
    fragColor = vec4(col * cover, cover) * qt_Opacity;
}
