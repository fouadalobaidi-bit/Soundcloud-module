#include <metal_stdlib>
using namespace metal;

// The sky of the app, drawn for each pixel: the color of the hour, stars, clouds that drift, the sun, rain and dust.

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 345.45));
    p += dot(p, p + 34.345);
    return fract(p.x * p.y);
}

static float noise(float2 p) {
    float2 i = floor(p), f = p - i, u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), u.x), mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), u.x), u.y);
}

static float fbm(float2 p, int octaves) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < octaves; i++) {
        v += a * noise(p);
        p = float2(p.x * 1.6 + p.y * 1.2 + 17.3, -p.x * 1.2 + p.y * 1.6 + 9.1);
        a *= 0.5;
    }
    return v;
}

static float3 ramp(float v, float3 a, float3 b, float3 c) {
    return v < 0.5 ? mix(a, b, smoothstep(0.0, 0.5, v)) : mix(b, c, smoothstep(0.5, 1.0, v));
}

static float cloudLayer(float2 uv, float2 scale, float speed, float seed, float time) {
    float2 p = float2(uv.x * scale.x + time * speed + seed, uv.y * scale.y + seed * 0.7);
    float q = fbm(p * 0.9, 3);
    return fbm(p + float2(1.9 * q, 1.2 * q + 4.2), 5);
}

[[ stitchable ]] half4 sky(float2 position, half4 color, float2 size, float time, float sun, float cover, float rain, float dust) {
    float2 uv = position / size;
    float v = uv.y, aspect = size.y / size.x;
    float2 p = float2(uv.x, uv.y * aspect);

    float day = smoothstep(-0.05, 0.25, sun), dusk = exp(-(sun / 0.14) * (sun / 0.14)), night = 1.0 - smoothstep(-0.25, -0.02, sun);
    float3 noon = ramp(v, float3(0.10, 0.26, 0.54), float3(0.18, 0.39, 0.68), float3(0.32, 0.51, 0.73));
    float3 evening = ramp(v, float3(0.07, 0.09, 0.17), float3(0.27, 0.17, 0.27), float3(0.58, 0.26, 0.22));
    float3 dark = ramp(v, float3(0.008, 0.010, 0.022), float3(0.022, 0.028, 0.060), float3(0.075, 0.085, 0.150));
    float3 base = mix(mix(dark, noon, day), evening, dusk * 0.95);

    float3 gray = ramp(v, float3(0.19, 0.23, 0.29), float3(0.27, 0.32, 0.39), float3(0.35, 0.40, 0.47)) * (0.28 + 0.72 * day);
    gray = mix(gray, gray * float3(1.15, 0.92, 0.92), dusk * 0.5);
    float heavy = smoothstep(0.5, 1.0, cover);
    base = mix(base, gray, smoothstep(0.55, 1.0, cover) * 0.92);
    base = mix(base, float3(0.52, 0.38, 0.23) * (0.20 + 0.80 * day), dust * 0.72);

    // Stars
    if (night > 0.0) {
        float total = 0.0;
        for (int k = 0; k < 2; k++) {
            float grid = k == 0 ? 26.0 : 14.0, least = k == 0 ? 0.90 : 0.93;
            float2 cell = floor(p * grid);
            float r = hash21(cell + float2(k * 7, 3));
            if (r > least) {
                float2 at = cell + 0.15 + 0.7 * float2(hash21(cell + float2(1.7, 9.2)), hash21(cell + float2(5.1, 2.3)));
                float d = length(p * grid - at) * size.x / grid;
                float wide = 0.9 + 1.5 * (r - least) / (1.0 - least);
                total += exp(-d * d / wide) * (0.6 + 0.4 * sin(time * (0.6 + r * 1.7) + r * 40.0)) * (k == 0 ? 0.7 : 1.0);
            }
        }
        base += total * night * (1.0 - smoothstep(0.3, 0.8, cover)) * (1.0 - 0.6 * v) * float3(0.95, 0.97, 1.0);
    }

    // Clouds
    if (cover > 0.02) {
        float shape = cloudLayer(p, float2(1.5, 2.6), 0.010, 3.1, time) * 0.72 + cloudLayer(p, float2(3.0, 5.6), 0.018, 11.7, time) * 0.34;
        float least = mix(0.64, 0.34, cover);
        float body = smoothstep(least, least + 0.26, shape) * smoothstep(0.02, 0.25, cover) * (1.0 - smoothstep(0.25, 0.95, v) * (1.0 - 0.75 * heavy));
        float3 lit = mix(mix(float3(0.20, 0.22, 0.30), float3(0.90, 0.93, 0.98), day), float3(0.78, 0.55, 0.55), dusk * 0.85);
        float3 cloud = mix(lit, lit * float3(0.60, 0.64, 0.72), smoothstep(0.0, 0.75, body) * 0.55 + 0.35 * heavy);
        base = mix(base, mix(cloud, base, 0.20), body * mix(0.58, 0.72, cover));
    }

    // The sun
    float high = saturate(sun), far = length(float2(uv.x - 0.82, (uv.y - mix(0.58, 0.09, smoothstep(0.0, 0.55, high))) * aspect));
    float glow = exp(-far * 3.2) * 0.30 + exp(-far * 9.0) * 0.34 + exp(-far * far * 420.0) * 0.50 * smoothstep(0.35, 0.60, sun);
    base += glow * smoothstep(-0.10, 0.12, sun) * (1.0 - smoothstep(0.35, 0.85, cover)) * (1.0 - 0.6 * dust) * mix(float3(1.0, 0.52, 0.26), float3(1.0, 0.90, 0.68), smoothstep(0.05, 0.35, sun));

    // Rain
    if (rain > 0.0) {
        float total = 0.0;
        for (int k = 0; k < 3; k++) {
            float grid = 18.0 + 12.0 * k, x = (uv.x + v * 0.10) * grid, column = floor(x), r = hash21(float2(column, k * 13 + 1));
            float y = v * (2.2 - 0.35 * k) - time * (1.6 - 0.25 * k) * (0.8 + 0.4 * r) + r * 9.0, row = floor(y), part = y - row;
            float chosen = hash21(float2(column + 0.5, row + k));
            if (chosen > 1.0 - 0.55 * rain) {
                float wide = abs(x - column - 0.2 - 0.6 * hash21(float2(row, column))) * size.x / grid;
                total += exp(-wide * wide * 1.6) * smoothstep(0.70, 0.92, part) * (1.0 - smoothstep(0.96, 1.0, part)) * (0.34 - 0.08 * k);
            }
        }
        base += total * float3(0.75, 0.84, 1.0) * (0.5 + 0.5 * day);
    }

    base += (hash21(position * 0.731) - 0.5) / 255.0; // no bands in the dark gradients
    return half4(half3(saturate(base)), 1.0);
}

// A black drop that hangs from the Dynamic Island: two shapes that run into each other like a liquid.
[[ stitchable ]] half4 drop(float2 position, half4 color, float2 size, float bottom, float y, float radius, float stretch, float join) {
    float2 p = float2(position.x - size.x * 0.5, position.y);
    float2 q = float2(max(abs(p.x) - 37.0, 0.0), p.y - (bottom - 18.35));
    float island = length(q) - 18.35;
    float ball = (length(float2(p.x, (p.y - y) / stretch)) - radius) / sqrt(max(1.0, stretch));
    float e = max(join - abs(island - ball), 0.0) / join, d = min(island, ball) - e * e * join * 0.25;
    float body = saturate(0.5 - d * 3.0);
    // A thin light on its edge, so that it shows on a night sky too. None on the island itself.
    float rim = smoothstep(-1.4, -0.3, d) * smoothstep(bottom + 1.0, bottom + 9.0, p.y) * 0.30;
    return half4(half3(rim * body), body);
}
