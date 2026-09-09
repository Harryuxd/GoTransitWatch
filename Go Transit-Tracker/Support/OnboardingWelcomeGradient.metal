//
//  OnboardingWelcomeGradient.metal
//  Living plasma field for onboarding welcome — not a LinearGradient lookalike.
//  Black canvas with flowing green (#2A9C64) blobs, warped bands, and grain.
//  No loops (SwiftUI stitchable metallib rejects them and breaks the app target).
//

#include <metal_stdlib>
using namespace metal;

// Cheap hash / value noise for organic motion + film grain.
static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/// 4-octave FBM unrolled — stitchable shaders cannot use for-loops reliably.
static inline float fbm(float2 p) {
    float v = 0.0;
    v += 0.50 * valueNoise(p);
    p = p * 2.07 + float2(1.7, 9.2);
    v += 0.25 * valueNoise(p);
    p = p * 2.07 + float2(1.7, 9.2);
    v += 0.125 * valueNoise(p);
    p = p * 2.07 + float2(1.7, 9.2);
    v += 0.0625 * valueNoise(p);
    return v;
}

/// SwiftUI stitchable colorEffect — plasma wash, not a flat vertical fade.
[[ stitchable ]] half4 onboardingWelcomeGradient(
    float2 position,
    half4 color,
    float2 size,
    float time
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;

    // Domain warp so shapes feel liquid, not circular.
    float2 warp = float2(
        fbm(uv * 2.4 + float2(time * 0.18, -time * 0.11)),
        fbm(uv * 2.4 + float2(-time * 0.14, time * 0.21) + 17.0)
    );
    float2 wuv = uv + (warp - 0.5) * 0.28;

    // Three bright green “plasma” cores that drift around the lower field.
    float2 c0 = float2(0.22 + sin(time * 0.41) * 0.35, 0.62 + cos(time * 0.33) * 0.22);
    float2 c1 = float2(0.72 + cos(time * 0.37) * 0.30, 0.78 + sin(time * 0.29) * 0.18);
    float2 c2 = float2(0.48 + sin(time * 0.55 + 1.2) * 0.40, 0.88 + cos(time * 0.19) * 0.12);

    float blob =
        exp(-distance(wuv, c0) * 4.2) * 1.15
        + exp(-distance(wuv, c1) * 3.6) * 0.95
        + exp(-distance(wuv, c2) * 5.0) * 0.80;

    // Curtain / ribbon bands (reads as shader, not a CSS gradient).
    float ribbons =
        sin((wuv.x * 6.5 + wuv.y * 2.0) - time * 1.1)
        * cos((wuv.y * 9.0) - time * 0.75);
    ribbons = ribbons * 0.5 + 0.5;
    ribbons = pow(ribbons, 2.4) * smoothstep(0.25, 0.95, uv.y);

    // Vertical falloff — still black up top, but edge is noisy / warped.
    float horizon = smoothstep(0.12, 0.78, wuv.y + fbm(wuv * 3.0 + time * 0.15) * 0.22);
    float field = saturate(horizon * (0.35 + blob * 0.95 + ribbons * 0.55));

    constexpr half3 black = half3(0.0h, 0.0h, 0.0h);
    constexpr half3 goGreen = half3(0.1647h, 0.6118h, 0.3922h);   // #2A9C64
    constexpr half3 hotLime = half3(0.55h, 0.90h, 0.55h);         // hotspot pop

    half3 rgb = mix(black, goGreen, half(field));
    // Hot cores punch brighter so motion is obvious.
    rgb = mix(rgb, hotLime, half(saturate(blob * 0.55) * field));

    // Animated film grain — classic “this is a shader” tell.
    float grain = hash21(position + float2(time * 60.0, time * 13.0));
    rgb += half3(grain - 0.5) * half(0.07 * (0.4 + field));

    return half4(rgb, 1.0h);
}
