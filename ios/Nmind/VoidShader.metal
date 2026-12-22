#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Nmind void: a kaleidoscope of light, drawn on the GPU for every pixel.
//
// The look follows fractal-flame kaleidoscope art (Seth's reference video, Dec 22): thin threads
// of light with bright cores and soft halos on a near-black ground, warm flame gradients, mirror
// symmetry, and an endless zoom inward. Each pixel's angle is folded into a mirrored wedge
// (never six-sided), its distance is gently compressed toward the edges, and the wedge point is
// run through a short chain of the classic flame variations (swirl, sinusoidal, spherical). Where
// the orbit passes close to a set of curves it lights up; the light is added in a flame gradient
// and tone-mapped by its log density, the way flame renderers do, so dense places glow without
// burning out. Two copies of the pattern an octave apart cross-fade forever, so you always travel
// inward. The centre of the zoom sits on the target, and the outer part of the picture swings
// after the trailing copy of it, so steering with your eyes bends the whole kaleidoscope.
//
// Safety: no part of the picture flashes. The app eases every input over a second or more and
// caps `flow`, so the zoom passes at most about one octave a second. The heartbeat swell (one per
// beat, 35 to 180 a minute, so under 3 a second) lifts brightness by at most about 22 percent,
// and the ripple is a moving ring.

static float3 flamePal(float t) {
    // a warm flame gradient that turns with the world's hue: violet, rose, amber, gold, cream
    return 0.55 + 0.45 * cos(6.2831853 * (t + float3(0.0, 0.15, 0.30)));
}

static float3 flame(float2 z, float seed, float time, float hue, float sharp, float detail, thread float &dens) {
    float3 col = float3(0.0);
    dens = 0.0;
    for (int k = 0; k < 6; k++) {
        float fk = float(k);
        float r2 = dot(z, z);
        float th = 0.5 * r2 + time * 0.03 + seed * 0.5 + fk * 0.45;
        float s = sin(th), c = cos(th);
        float2 sw = float2(z.x * c - z.y * s, z.x * s + z.y * c);                 // swirl
        float2 sn = sin(z * 1.5 + float2(seed + fk * 0.9, seed * 1.3 - fk * 0.6)); // sinusoidal
        float2 sp = z / (r2 + 0.3);                                                // spherical
        float w1 = 0.5 + 0.4 * sin(seed * 1.1 + fk * 1.7);
        float w2 = 0.5 + 0.4 * cos(seed * 0.7 + fk * 1.3);
        z = sw * w1 * 0.95 + sn * (1.0 - w1) * 1.15 + sp * w2 * 0.45
            + 0.28 * float2(sin(seed * 1.3 + fk * 2.1), cos(seed * 0.9 + fk * 1.7));
        // threads: where the orbit passes near a wavy line or a ring
        float t1 = abs(z.y + 0.3 * sin(2.1 * z.x + fk));
        float t2 = abs(length(z) - 0.8 - 0.1 * fk);
        float env = exp(-t1 * 2.2);
        // fine silky strands bundled along the main threads
        float strands = exp(-abs(sin(z.y * 9.0 + z.x * 1.7 + fk)) * sharp * 0.35) * env * 0.55 * detail;
        float g = exp(-t1 * sharp) * 1.2 + strands + 0.45 * exp(-t2 * sharp * 1.4);
        float veil = (0.03 * env + 0.06 * exp(-t1 * sharp * 0.12)) * (0.6 + 0.4 * detail);
        float ci = hue + fk * 0.11 + 0.12 * sin(sqrt(r2) * 1.7 + seed);
        float3 cc = pow(flamePal(ci), float3(1.8));
        col += (g + veil) * cc;
        dens += g + veil;
    }
    return col;
}

[[ stitchable ]] half4 nmindVoid(float2 position, half4 currentColor,
                                 float2 size, float2 home, float2 target, float2 lag, float time, float flow,
                                 float focus, float deep, float beat, float folds,
                                 float hue, float iters, float wash, float bright, float kseed,
                                 float beatPhase, float ripple, float heartCalm) {
    float F = clamp(focus, 0.0, 1.0);
    float m = min(size.x, size.y);
    float2 h = size * home;
    float zoom = 1.0 - 0.045 * beat;                 // the beat pulls you forward a touch
    float2 p = (position - h) / m * zoom;
    float2 T = (target - home) * size / m;           // where you look: the heart of the zoom
    float2 Tl = (lag - home) * size / m;             // the outer picture trails it

    // the centre of the kaleidoscope: on the target near the middle, swinging after it further out
    float2 c = T;
    for (int i = 0; i < 2; i++) {
        float k = smoothstep(0.0, 0.6, length(p - c));
        c = mix(T, Tl, k);
    }
    float2 d = p - c;
    float r = length(d) + 1e-5;
    float seg = 6.2831853 / max(folds, 3.0);
    float a = atan2(d.y, d.x) + time * 0.015;
    float af = abs(a - seg * floor(a / seg) - seg * 0.5);   // mirrored wedge
    float rc = r / (1.0 + 0.8 * r);                          // calmer toward the edges
    float2 q0 = float2(rc * cos(af), rc * sin(af));

    float detail = clamp((iters - 1.0) / 2.5, 0.0, 1.0);
    float3 col = float3(0.0);
    float dens = 0.0, ws = 0.0;
    for (int i = 0; i < 2; i++) {
        // two copies an octave apart; as flow grows each one swells toward you and fades out
        // just as the next one fades in, so the zoom never ends and never jumps
        float L = fract(-flow * 0.22 + float(i) * 0.5);
        float sc = exp2(L * 2.0) * 1.8;
        float wl = sin(3.14159265 * L);
        float wgt = wl * wl * wl * wl;
        float sharp = min(mix(30.0, 55.0, F), m / (sc * 1.5));   // never thinner than a pixel
        float dn;
        float3 cl = flame(q0 * sc - float2(1.0, 0.0), kseed + float(i) * 0.7, time, hue, sharp, detail, dn);
        col += cl * wgt;
        dens += dn * wgt;
        ws += wgt;
    }
    col /= max(ws, 1e-4);
    dens /= max(ws, 1e-4);

    // log-density tone mapping, as flame renderers do: dense light glows, never burns out
    float lum = log(1.0 + dens * 1.6) / (dens + 1e-4);
    float3 light = col * lum * mix(0.55, 1.25, F) * (1.0 + 0.22 * beat) * bright;
    // the outer edge falls back into the dark, like the far rim of a scope
    light *= 0.5 + 0.5 * exp(-r * 1.0);

    // the light at the far end, on the target. It swells with each heartbeat and grows as your
    // heart slows.
    float rt = length(p - T);
    float coreR = mix(0.03, 0.075, deep * F) * (1.0 + 0.35 * beat) * (1.0 + 0.6 * heartCalm);
    float cr = rt / coreR;
    light += exp(-cr * cr) * mix(0.35, 1.2, max(deep * F, 0.3 * heartCalm)) * (1.0 + 0.5 * beat)
             * float3(1.0, 0.92, 0.85) * bright;

    // one soft ripple rolls out from the light on every beat
    float wr = mix(0.03, 0.75, beatPhase);
    float rd = (rt - wr) / mix(0.012, 0.05, beatPhase);
    float fade = (1.0 - beatPhase) * (1.0 - beatPhase);
    light += exp(-rd * rd) * fade * 0.45 * ripple * float3(1.0, 0.6, 0.72) * bright;

    float gray = (light.r + light.g + light.b) / 3.0;
    light = mix(light, float3(gray), clamp(wash, 0.0, 1.0));
    float3 outc = 1.0 - exp(-light * 1.6);
    outc = pow(outc, float3(1.35));
    float3 bg = float3(6.0, 6.0, 20.0) / 255.0;
    outc = bg + outc * (1.0 - bg);
    return half4(half3(outc), 1.0h);
}
