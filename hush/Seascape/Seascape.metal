#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Hush's living seascape: the app icon's moon and four waves, with the mix's
// weather in it. `u` is SeascapeState.vector; keep the indices in step.

namespace sea {
    constant int altitudeIndex = 24;
    constant int swellIndex = 25;
    constant int rainIndex = 26;
    constant int embersIndex = 27;
    constant int mistIndex = 28;
    constant int auroraIndex = 29;
    constant int starsIndex = 30;
    constant int stormIndex = 31;
    constant int lightsIndex = 32;
    constant int birdsIndex = 33;
    constant int moonXIndex = 34;
    constant int horizonIndex = 35;
    constant int moonRadiusIndex = 36;
    constant int daylightIndex = 37;

    static float hash11(float p) {
        p = fract(p * 0.1031);
        p *= p + 33.33;
        p *= p + p;
        return fract(p);
    }

    static float hash21(float2 p) {
        float3 p3 = fract(float3(p.xyx) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
    }

    static float2 hash22(float2 p) {
        float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.xx + p3.yz) * p3.zy);
    }

    static float noise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
                   mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), f.x), f.y);
    }

    static float3 rgb(device const float *u, int slot) {
        return float3(u[slot * 3], u[slot * 3 + 1], u[slot * 3 + 2]);
    }

    // Top edge of one wave. The two sines give the icon's lopsided crests;
    // each layer drifts at its own pace.
    static float waveEdge(float x, int layer, float time, float unit, float horizon, float span, float swell) {
        float l = float(layer);
        float wavelength = clamp(unit * (1.25 - 0.12 * l), 60.0, 1100.0);
        float k = 6.28318 / wavelength;
        float speed = (0.10 + 0.035 * l) * (layer % 2 == 0 ? 1.0 : -1.0);
        float phase = l * 1.9 + time * speed * (0.7 + 0.8 * swell);
        float shape = sin(x * k + phase) + 0.36 * sin(x * k * 2.1 - phase * 1.3 + l);
        float breathe = 0.85 + 0.15 * sin(time * 0.21 + l * 1.3);
        float amplitude = unit * (0.024 + 0.022 * swell) * breathe;
        return horizon + span * (0.02 + 0.235 * l) + shape * amplitude;
    }

    static float gull(float2 p, float size, float flap) {
        p /= size;
        p.x = abs(p.x);
        float wing = -0.38 * sin(min(p.x, 1.0) * 2.4) * (0.75 + 0.35 * flap);
        float d = abs(p.y - wing) * size;
        float body = smoothstep(1.0, 0.86, p.x);
        return body * (1.0 - smoothstep(0.35, 1.35, d));
    }
}

[[ stitchable ]] half4 seascape(float2 position, half4 color, float2 size, float time,
                                device const float *u, int count) {
    using namespace sea;
    if (count < 40) { return color; }

    float altitude = u[altitudeIndex];
    float swell = u[swellIndex];
    float rain = u[rainIndex];
    float embers = u[embersIndex];
    float mist = u[mistIndex];
    float day = u[daylightIndex];
    float unit = min(size.x * 1.2, size.y);
    float horizon = u[horizonIndex] * size.y;
    float span = size.y - horizon;
    float2 uv = position / size;

    // Sky
    float skyT = saturate(position.y / max(horizon + span * 0.15, 1.0));
    float3 c = mix(rgb(u, 0), rgb(u, 1), smoothstep(0.0, 1.0, skyT));

    // Moon: from tucked behind the water to clear above it.
    float radius = u[moonRadiusIndex] * min(size.x, size.y);
    float rise = altitude >= 0.0 ? mix(0.42, -1.55, altitude) : mix(0.42, 2.2, -altitude);
    float2 moon = float2(u[moonXIndex] * size.x, horizon + rise * radius);
    float dMoon = distance(position, moon);
    float moonUp = smoothstep(-1.0, 0.1, altitude);

    // Stars, fading toward the horizon and around the moon
    float starLevel = u[starsIndex];
    if (starLevel > 0.01 && position.y < horizon + unit * 0.06) {
        float2 cell = position / max(unit * 0.052, 9.0);
        float2 id = floor(cell);
        float2 jitter = hash22(id);
        float exists = step(0.80, hash21(id + 7.0));
        float d = length(fract(cell) - 0.15 - 0.7 * jitter);
        float twinkle = 0.6 + 0.4 * sin(time * (0.5 + jitter.x * 1.2) + jitter.y * 6.283);
        float star = exists * (1.0 - smoothstep(0.02, 0.075, d)) * twinkle * (0.25 + 0.75 * jitter.y);
        star *= (1.0 - 0.85 * skyT) * smoothstep(radius * 1.1, radius * 2.6, dMoon);
        c += star * starLevel * 0.75;
    }

    // Aurora: slow curtains that lean and shimmer
    float aurora = u[auroraIndex];
    if (aurora > 0.01) {
        float curtain = 0.0;
        for (int i = 0; i < 2; i++) {
            float fi = float(i);
            float bend = 0.10 * sin(uv.x * 5.0 + time * 0.09 + fi * 2.1) + 0.05 * sin(uv.x * 11.0 - time * 0.13);
            float y = uv.y / max(u[horizonIndex], 0.05) - (0.34 + 0.2 * fi) - bend;
            float body = exp(-max(y, 0.0) * 14.0) * exp(-max(-y, 0.0) * 3.4);
            float rays = 0.55 + 0.45 * noise(float2(uv.x * 26.0 + bend * 30.0, time * 0.16 + fi * 9.0));
            curtain += body * rays * (1.0 - 0.35 * fi);
        }
        float3 tint = mix(rgb(u, 2), float3(0.48, 0.42, 0.85), smoothstep(0.1, 0.9, uv.x + 0.2 * sin(time * 0.05)));
        c = mix(c + tint * curtain * 0.55 * aurora, mix(c, tint, curtain * 0.30 * aurora), day);
    }

    // Glow, then the disc
    float halo = exp(-pow(max(dMoon - radius, 0.0) / (radius * 2.3), 1.0));
    c = mix(c, rgb(u, 2), halo * (0.62 - 0.12 * day) * moonUp);

    float storm = u[stormIndex];
    if (storm > 0.01) {
        // Far-off lightning as a slow swell of light behind the clouds, never
        // a strobe: over a second up, longer down, many seconds apart.
        float beat = time / 11.0;
        float roll = hash11(floor(beat) + 3.0);
        float t = fract(beat);
        float pulse = smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.12, 0.36, t)) * step(0.35, roll);
        float2 at = float2(mix(0.1, 0.9, hash11(floor(beat))), u[horizonIndex] * 0.55);
        float cloud = 0.45 + 0.55 * noise(float2(uv.x * 4.0, uv.y * 7.0 + 3.0));
        float spread = exp(-dot((uv - at) * float2(1.6, 2.6), (uv - at) * float2(1.6, 2.6)) * 3.0);
        c += float3(0.62, 0.64, 0.86) * pulse * spread * cloud * storm * mix(0.42, 0.12, day);
        // Cloud bank
        float bank = noise(float2(uv.x * 3.0 + time * 0.012, uv.y * 6.0)) * 0.6
                   + noise(float2(uv.x * 7.0 - time * 0.02, uv.y * 12.0)) * 0.4;
        c = mix(c, rgb(u, 0), smoothstep(0.42, 0.85, bank) * (1.0 - skyT * 0.8) * 0.55 * storm);
    }

    float disc = 1.0 - smoothstep(radius - 0.75, radius + 0.75, dMoon);
    float3 moonColor = rgb(u, 3);
    float2 surface = (position - moon) / max(radius, 1.0);
    float seas = smoothstep(0.52, 0.72, noise(surface * 2.3 + 11.0)) * 0.035;
    float limb = 1.0 - mix(0.09, 0.02, day) * smoothstep(0.55, 1.0, length(surface));
    c = mix(c, moonColor * limb * (1.0 - seas * (1.0 - 0.5 * day)), disc);

    // Gulls
    float birds = u[birdsIndex];
    if (birds > 0.01 && position.y < horizon) {
        float ink = 0.0;
        for (int i = 0; i < 5; i++) {
            float fi = float(i);
            float speed = 0.010 + 0.004 * hash11(fi + 1.0);
            float x = fract(hash11(fi * 3.7) + time * speed) * 1.2 - 0.1;
            float y = (0.22 + 0.42 * hash11(fi * 5.1)) * u[horizonIndex] + 0.012 * sin(time * 0.5 + fi * 2.0);
            float s = unit * (0.012 + 0.010 * hash11(fi * 9.3));
            ink = max(ink, gull(position - float2(x, y) * size, s, sin(time * (2.2 + fi * 0.2) + fi)));
        }
        c = mix(c, mix(rgb(u, 7), rgb(u, 5) * 0.55, day), ink * 0.8 * birds);
    }

    // City lights: soft bokeh gathered along the horizon
    float lights = u[lightsIndex];
    if (lights > 0.01) {
        float2 cell = float2(position.x / (unit * 0.085), (position.y - horizon) / (unit * 0.085));
        float2 id = floor(cell);
        float3 sum = float3(0.0);
        float clear = 1.0 - disc;
        for (int dx = -1; dx <= 1; dx++) {
            for (int dy = -1; dy <= 1; dy++) {
                float2 n = id + float2(dx, dy);
                if (n.y > 0.0 || n.y < -3.0) { continue; }
                float2 h = hash22(n + 21.0);
                float on = step(0.45 - 0.12 * n.y, hash21(n + 5.0));
                float d = distance(cell, n + 0.2 + 0.6 * h);
                float r = 0.10 + 0.20 * h.x;
                float glimmer = 0.75 + 0.25 * sin(time * (0.2 + 0.4 * h.y) + h.x * 6.283);
                float spot = (1.0 - smoothstep(r - 0.05, r + 0.05, d)) * 0.42 + exp(-d * 5.0) * 0.16;
                sum += mix(float3(1.0, 0.72, 0.42), float3(1.0, 0.88, 0.72), h.y) * spot * on * glimmer;
            }
        }
        c = mix(c + sum * 0.55 * lights * clear, mix(c, float3(0.98, 0.74, 0.52), saturate(sum.r) * 0.7 * lights * clear), day);
    }

    // Water, back to front
    for (int i = 0; i < 4; i++) {
        float edge = waveEdge(position.x, i, time, unit, horizon, span, swell);
        float depth = position.y - edge;
        float cover = smoothstep(-0.6, 0.6, depth);
        if (cover <= 0.0) { continue; }

        float3 water = rgb(u, 4 + i);
        float3 next = i < 3 ? rgb(u, 5 + i) : water * mix(0.72, 1.02, day);
        water = mix(water, next, smoothstep(0.0, span * 0.42, depth) * 0.42);

        // Moonlight: a rim along the crest, and a broken path below the moon
        float lit = moonUp * saturate(1.0 - float(i) * 0.24);
        float across = abs(position.x - moon.x);
        float rim = exp(-depth / (unit * 0.010)) * exp(-across / (radius * 2.2));
        float ripple = noise(float2(position.x / (unit * 0.075), depth / (unit * 0.0085) - time * 0.55 + float(i) * 13.0));
        float widen = radius * (0.55 + depth / max(span, 1.0) * 1.3);
        float path = smoothstep(0.56, 0.80, ripple) * exp(-pow(across / widen, 2.0)) * smoothstep(0.0, unit * 0.02, depth);
        water = mix(water, moonColor, saturate(rim * 0.34 + path * 0.30) * lit);

        // Mist pools in the troughs between layers
        if (mist > 0.01) {
            float drift = noise(float2(position.x / (unit * 0.55) - time * 0.05 * float(i + 1), float(i) * 7.0 + time * 0.03));
            float pool = smoothstep(0.0, span * 0.26, depth) * drift;
            water = mix(water, mix(rgb(u, 1), rgb(u, 4), 0.55), pool * 0.34 * mist);
        }
        c = mix(c, water, cover);
    }

    // Rain in three depths
    if (rain > 0.01) {
        float streaks = 0.0;
        for (int i = 0; i < 3; i++) {
            float fi = float(i);
            float depthScale = 1.0 + fi * 0.55;
            float2 p = position / depthScale;
            p.x += p.y * 0.10;
            float column = unit * 0.024;
            float id = floor(p.x / column);
            float r = hash11(id + fi * 57.0);
            float length_ = unit * (0.10 + 0.08 * r);
            float fall = p.y / (unit * 0.62) - time * (1.05 + 0.5 * r) + hash11(id * 3.3 + fi) * 17.0;
            float drop = floor(fall);
            float on = step(1.0 - 0.55 * rain, hash21(float2(id * 1.37 + 0.5, drop * 2.71 + fi * 13.0)));
            float along = fract(fall) * unit * 0.62;
            float streak = smoothstep(unit * 0.62 - length_, unit * 0.62, along) * step(along, unit * 0.62 - 1.0);
            float offset = (0.25 + 0.5 * hash11(id * 1.7 + drop)) * column;
            float thin = 1.0 - smoothstep(0.25, 0.95, abs(fract(p.x / column) * column - offset));
            streaks += streak * thin * on * (0.22 + 0.13 * fi);
        }
        float3 tint = mix(float3(0.78, 0.86, 0.95), rgb(u, 5) * 0.75, day);
        c = mix(c, tint, saturate(streaks) * (0.35 + 0.35 * rain));
    }

    // Embers rising from below, dimming as they climb
    if (embers > 0.01) {
        float3 hearth = float3(1.0, 0.45, 0.16);
        float warmth = exp(-(1.0 - uv.y) * 3.2) * (0.86 + 0.14 * noise(float2(time * 1.7, 2.0)));
        c = mix(c, hearth, warmth * 0.26 * embers);
        for (int i = 0; i < 2; i++) {
            float fi = float(i);
            float cellSize = unit * (0.13 - 0.035 * fi);
            float2 p = position / cellSize;
            p.y += time * (0.22 + 0.13 * fi);
            p.x += 0.35 * sin(p.y * 0.9 + time * 0.25 + fi * 2.0);
            float2 id = floor(p);
            float2 h = hash22(id + fi * 31.0);
            float on = step(1.0 - 0.52 * embers, hash21(id + 3.0 + fi));
            float d = length(fract(p) - 0.2 - 0.6 * h) * cellSize;
            float size_ = 0.7 + 1.5 * h.x;
            float flicker = 0.55 + 0.45 * sin(time * (2.0 + 3.0 * h.y) + h.x * 6.283);
            float ember = (1.0 - smoothstep(size_ * 0.5, size_ * 1.4, d)) + 0.30 * exp(-d / (size_ * 2.4));
            float fade = smoothstep(0.12, 0.95, uv.y);
            c += mix(float3(1.0, 0.62, 0.28), float3(1.0, 0.34, 0.12), h.y) * ember * on * flicker * fade * mix(0.95, 0.45, day);
        }
    }

    // Film grain, as in the artwork; also keeps the gradients from banding
    float grain = hash21(floor(position * 2.0) + 0.5) - 0.5;
    c += grain * mix(0.020, 0.014, day);

    return half4(half3(saturate(c)), 1.0) * color.a;
}
