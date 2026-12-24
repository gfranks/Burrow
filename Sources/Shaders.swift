/// Compiled when the app starts, so building needs no Metal toolchain.
/// `t` runs from 0 to 1 over an hour. Every motion repeats a whole number of times in that span, so the loop has no visible seam.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms { float2 size; float t; };
constant float TAU = 6.28318530718;

vertex float4 fullScreen(uint i [[vertex_id]]) {
    return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1);
}

float hash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// Centered, one unit tall, y pointing down.
float2 place(float4 pos, constant Uniforms &u) { return (pos.xy - 0.5 * u.size) / u.size.y; }

// A little noise hides banding in smooth color.
float4 finish(float3 c, float4 pos) { return float4(c + (hash(pos.xy * 0.731) - 0.5) / 128, 1); }

constant float3 blobColor[5] = {
    float3(0.42, 0.16, 0.62), float3(0.08, 0.38, 0.66), float3(0.90, 0.34, 0.42), float3(0.10, 0.56, 0.56), float3(0.24, 0.18, 0.60)
};
constant float2 blobTurns[5] = { float2(31, 43), float2(37, 29), float2(23, 41), float2(47, 34), float2(28, 38) };

fragment float4 gradient(float4 pos [[position]], constant Uniforms &u [[buffer(0)]]) {
    float2 p = place(pos, u);
    float aspect = u.size.x / u.size.y;
    float3 c = float3(0.06, 0.07, 0.19);
    for (int i = 0; i < 5; i++) {
        float2 a = TAU * (u.t * blobTurns[i] + float2(i * 0.21, i * 0.37));
        float2 center = float2(0.48 * aspect * sin(a.x), 0.45 * cos(a.y));
        float2 d = p - center;
        c = mix(c, blobColor[i], 0.8 * exp(-3.0 * dot(d, d)));
    }
    return finish(c, pos);
}

fragment float4 stars(float4 pos [[position]], constant Uniforms &u [[buffer(0)]]) {
    float2 p = place(pos, u);
    float haze = 0.5 + 0.25 * sin(p.x * 2.1 + TAU * u.t * 20) + 0.25 * sin(p.y * 3.3 - p.x + TAU * u.t * 14);
    float3 c = mix(float3(0.008, 0.012, 0.035), float3(0.06, 0.035, 0.12), haze);
    for (int i = 0; i < 12; i++) {
        float z = fract(i / 12.0 + u.t * 50);
        float scale = mix(14.0, 0.8, z);
        float2 g = p * scale + i * 17.31, id = floor(g);
        if (hash(id + i * 7.13) < 0.55) continue;
        float2 offset = (float2(hash(id + 3.1), hash(id + 8.7)) - 0.5) * 0.6;
        float d = length(fract(g) - 0.5 - offset) / scale;
        float size = mix(0.0008, 0.0028, z);
        float fade = smoothstep(0.0, 0.25, z) * (1 - smoothstep(0.85, 1.0, z));
        float3 tint = mix(float3(0.7, 0.82, 1), float3(1, 0.88, 0.74), hash(id + 5.5));
        c += tint * fade * exp(-d * d / (size * size));
    }
    return finish(c, pos);
}

fragment float4 waves(float4 pos [[position]], constant Uniforms &u [[buffer(0)]]) {
    float2 p = place(pos, u);
    float3 c = mix(float3(0.13, 0.11, 0.30), float3(0.96, 0.52, 0.42), smoothstep(-0.5, 0.12, p.y));
    float2 sun = p - float2(0.35, -0.10);
    c += float3(0.5, 0.32, 0.16) * exp(-14.0 * dot(sun, sun));
    c = mix(c, float3(1, 0.88, 0.70), smoothstep(0.0765, 0.075, length(sun)));
    for (int i = 0; i < 6; i++) {
        float n = i;
        float crest = -0.02 + 0.09 * n
            + 0.030 * sin(p.x * (2.6 - 0.2 * n) + TAU * (u.t * (60 + 13 * i) + n * 0.31))
            + 0.014 * sin(p.x * (5.7 + 0.3 * n) - TAU * (u.t * (85 + 7 * i) + n * 0.57));
        float depth = p.y - crest;
        float3 water = mix(float3(0.62, 0.31, 0.46), float3(0.05, 0.07, 0.20), n / 5);
        water *= 0.82 + 0.38 * exp(-9.0 * max(depth, 0.0));
        c = mix(c, water, smoothstep(0.0, 1.5 / u.size.y, depth));
    }
    return finish(c, pos);
}
"""
