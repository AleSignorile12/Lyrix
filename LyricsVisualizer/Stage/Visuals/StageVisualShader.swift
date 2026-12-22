import Foundation

/// The visuals themselves (Metal Shading Language).
let stageVisualShader = #"""
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 size;      // pixels
    float time;       // seconds, frozen when paused
    float kick;       // how hard the last beat hit, 0…1, fading
    float step;       // beats so far, easing from one to the next
    float3 first;     // the album colour
    float3 second;    // its counterpart
    int style;
    float maxLuminance;
};

struct Out { float4 position [[position]]; float2 uv; };

vertex Out stageVisualVertex(uint id [[vertex_id]]) {
    float2 corner = float2((id << 1) & 2, id & 2);  // one triangle covering the screen
    Out out;
    out.position = float4(corner * 2 - 1, 0, 1);
    out.uv = float2(corner.x, 1 - corner.y);
    return out;
}

static float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3 - 2 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), u.x), mix(hash(i + float2(0, 1)), hash(i + 1), u.x), u.y);
}

static float fbm(float2 p) {
    float v = 0, a = 0.5;
    for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; }
    return v;
}

static float blob(float2 p, float2 c, float r) { float2 d = p - c; return exp(-dot(d, d) / (r * r)); }

static float specks(float2 p, float density, float t) {
    float2 cell = floor(p * density), f = fract(p * density);
    float h = hash(cell);
    if (h < 0.82) return 0;
    float2 c = float2(hash(cell + 3.1), hash(cell + 7.7));
    return smoothstep(0.16, 0.0, length(f - c)) * (0.5 + 0.5 * sin(t * 1.5 + h * 40));
}

/// A warm version of a colour, for the bright rims of light.
static float3 warm(float3 c) { return mix(c, float3(1.0, 0.85, 0.45), 0.45); }

// A row of light beads growing from left to right, the second colour mirrored below.
// The row marches one bead a beat; the newest swells on the hit.
static float3 beads(float2 p, float aspect, constant Uniforms &u) {
    float3 col = 0;
    float drift = fract(u.step / 9);
    for (int i = 0; i < 9; i++) {
        float k = (float(i) + drift) / 9;               // 0 left … 1 right
        float x = k * 1.1 - 0.05;
        float grow = k * k * (1 + (i == 8 ? 0.6 * u.kick : 0));
        float width = 0.02 + 0.07 * k;
        float dx = (p.x - x) * aspect;
        float shape = exp(-dx * dx / (width * width));
        float up = exp(-pow((p.y - 0.42) / (0.03 + 0.24 * grow), 2));
        float down = exp(-pow((p.y - 0.66 - 0.06 * grow) / (0.02 + 0.2 * grow), 2)) * smoothstep(0.15, 0.4, k);
        col += shape * (u.first * up + u.second * down * 0.9);
    }
    col += u.first * exp(-pow((p.y - 0.42) / 0.012, 2)) * 0.6;
    return col;
}

// Glowing drops on a slowly bending grid, with dark film bands. They swell on the hit.
static float3 drops(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y);
    q += 0.06 * float2(fbm(q * 2 + t * 0.05 + u.step * 0.03), fbm(q * 2 - t * 0.04)) - 0.03;
    float2 cell = floor(q * 26), f = fract(q * 26) - 0.5;
    float h = hash(cell);
    float r = (0.12 + 0.22 * h * (0.6 + 0.4 * sin(t * 0.8 + h * 30))) * (1 + 0.5 * u.kick);
    float dot = smoothstep(r, r * 0.3, length(f));
    float3 tint = mix(u.second, u.first, smoothstep(0.1, 0.95, p.y + 0.1 * sin(p.x * 3 + t * 0.1)));
    float bands = 0.35 + 0.65 * smoothstep(0.05, 0.3, abs(fract(p.x * 2.2 + 0.1 * sin(t * 0.05)) - 0.5));
    return tint * dot * bands * (0.6 + 0.4 * fbm(q * 3 + t * 0.1));
}

// Light split into stripes inside a soft column. Each stripe reaches out on its own with the
// music, like the bands of an equalizer, and further on the beat.
static float3 prism(float2 p, float t, constant Uniforms &u) {
    float stripes = 14;
    float row = p.y * stripes;
    float index = floor(row), f = fract(row);
    float stripe = smoothstep(0.0, 0.15, f) * smoothstep(1.0, 0.55, f);
    float own = hash(float2(index, 4.1));
    float reach = 0.24 * noise(float2(index * 0.7 + own * 5.0, u.step * 0.9 + t * 0.4))
                + 0.12 * u.kick * (0.5 + own);
    float edge = 0.6 - reach + 0.05 * sin(p.y * 3 + t * 0.15);
    float column = smoothstep(edge - 0.06, edge + 0.08, p.x);
    float3 tint = mix(u.second, warm(u.first), smoothstep(edge, 1.0, p.x));
    float flicker = 0.85 + 0.15 * noise(float2(p.y * 40, t * 3));
    return tint * column * stripe * flicker * (1 + 0.4 * u.kick);
}

// Grain like a print of a soft gradient: finer than the film grain, and it stays with the
// picture (fresh a few times a second), so smooth light reads as velvet.
static float grain(float2 p, float t, constant Uniforms &u) {
    return hash(floor(p * u.size) + floor(t * 12.0) * 7.3) - 0.5;
}

// Silk: thin ribbons of light arching over a dark horizon, twisting as they go, crossing and
// lighting each other up. On the beat they swell and lift a little.
static float3 silk(float2 p, float t, float aspect, constant Uniforms &u) {
    float x = p.x * aspect;
    float3 col = 0;
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float lift = 0.015 * sin(u.step * 1.3 + fi * 2.0);
        // All of them dip toward one point on the horizon, then fan apart toward the edges.
        float meet = p.x - 0.5 - 0.12 * sin(t * 0.05 + 1.3);
        float fan = (fi - 2.0) * 0.07 * smoothstep(0.0, 0.45, abs(meet));
        float y = 0.62 + lift + fan - 0.16 * exp(-meet * meet * 5.0)
                + 0.05 * sin(x * (1.1 + fi * 0.35) + t * (0.08 + fi * 0.03) + fi * 1.7);
        float twist = abs(sin(x * (1.6 + fi * 0.4) - t * 0.12 + fi * 2.3));
        float width = (0.0015 + 0.009 * twist) * (1 + 0.6 * u.kick);
        float d = p.y - y;
        float core = exp(-d * d / (width * width));
        float haze = exp(-abs(d) * 16.0) * 0.07;
        float3 tint = mix(u.first, u.second, fi / 4.0);
        col += tint * haze + mix(tint, warm(u.first), 0.5) * core * (0.25 + 0.6 * twist);
    }
    // The ground glows faintly under the ribbons; the sky above is nearly black.
    col += mix(u.second, u.first, p.x) * smoothstep(0.6, 1.0, p.y) * 0.08;
    return col * (1 + 0.45 * grain(p, t, u));
}

// Halftone: a slow shape of light printed as a grid of dots, big where it's bright and tiny
// where it's dark. The grid sits at an angle, like print; the dots swell on the beat.
static float3 halftone(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y);
    float shape = smoothstep(0.3, 0.9, fbm(q * 1.4 + float2(t * 0.05, -t * 0.035) + u.step * 0.04));
    shape = max(shape, blob(q, float2(aspect * (0.5 + 0.3 * sin(t * 0.07)), 0.5 + 0.2 * cos(t * 0.05)), 0.32));
    float angle = 0.26;
    float2 g = float2x2(cos(angle), -sin(angle), sin(angle), cos(angle)) * q * 26.0;
    float2 cell = fract(g) - 0.5;
    float radius = 0.52 * shape * (1 + 0.22 * u.kick);
    float dot_ = smoothstep(radius, radius - 0.08, length(cell));
    float3 tint = mix(u.second, warm(u.first), shape);
    return tint * dot_;
}

// Halo: a ring of light around a dark centre, its edge sharp inside and bleeding outward,
// the colours wheeling slowly round it. It breathes out on every beat.
static float3 halo(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2((p.x - 0.5) * aspect, p.y - 0.52);
    float r = length(q), a = atan2(q.y, q.x);
    float wobble = 0.035 * (fbm(float2(a * 2.0, t * 0.1)) - 0.5);
    float radius = 0.3 + wobble + 0.012 * sin(u.step * 3.14159) + 0.02 * u.kick;
    float d = r - radius;
    float ring = d < 0 ? exp(-d * d / 0.0012) : exp(-d * 5.5);
    float rays = 0.75 + 0.25 * noise(float2(a * 14.0, t * 0.3));
    float turn = 0.5 + 0.5 * sin(a + t * 0.08);
    float3 tint = mix(u.second, u.first, turn);
    tint = mix(tint, warm(u.first), smoothstep(0.0, 0.3, q.y) * 0.5);  // warmer at the bottom
    float3 col = tint * ring * rays * (0.65 + 0.35 * smoothstep(-0.3, 0.3, q.y));
    return col * (1 + 0.5 * grain(p, t, u));
}

// Beam: a narrow column of light rising from a bright point on the horizon, a soft cone
// around it and a glow along the ground. It flares and widens on the beat.
static float3 beam(float2 p, float t, float aspect, constant Uniforms &u) {
    float source = 0.8;
    float dx = (p.x - 0.5 - 0.04 * sin(t * 0.06)) * aspect;
    float above = max(source - p.y, 0.0), below = max(p.y - source, 0.0);
    float spread = 1 + 0.5 * u.kick;
    float core = exp(-dx * dx / ((0.00008 + 0.002 * above) * spread)) * exp(-above * 2.6) * 0.8;
    float width = (0.03 + 0.3 * above) * spread;
    float cone = exp(-dx * dx / (width * width)) * exp(-above * 1.8) * 0.3;
    float ground = exp(-abs(p.y - source) * 18.0) * exp(-abs(dx) * 0.9) * 0.45;
    float r = length(float2(dx, p.y - source));
    float star = exp(-r * 12.0) * 0.8 * (1 + u.kick);
    float rays = 0.8 + 0.2 * noise(float2(atan2(dx, above + 0.02) * 18.0, t * 0.4));
    float3 col = warm(u.first) * (core + star) + mix(u.second, u.first, 0.4) * cone * rays
               + u.second * ground + u.second * exp(-below * 6.0) * 0.08 * step(source, p.y);
    return col * (1 + 0.4 * grain(p, t, u));
}

// Flare: a long thin streak of light across the screen with a warm glow where it's brightest
// and faint rays around it, like a lens catching the sun. The streak stretches on the beat.
static float3 flare(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 c = float2(0.5 + 0.12 * sin(t * 0.04), 0.5 + 0.05 * sin(t * 0.07));
    float2 d = float2((p.x - c.x) * aspect, p.y - c.y);
    float r = length(d), a = atan2(d.y, d.x);
    float streak = exp(-d.y * d.y / 0.00025) * exp(-abs(d.x) * (1.4 - 0.5 * u.kick));
    float wide = exp(-d.y * d.y / 0.01) * exp(-abs(d.x) * 2.5) * 0.35;
    float glow = exp(-r * 4.5);
    float rays = pow(noise(float2(a * 16.0, t * 0.2)), 3.0) * exp(-r * 2.5) * 0.6;
    float3 col = warm(u.first) * (streak + glow * 0.8) + u.first * wide + mix(u.first, u.second, 0.6) * rays;
    col += u.second * exp(-abs(d.y + 0.25) * 6.0) * 0.12;  // a faint second band below
    return col * (1 + 0.4 * grain(p, t, u));
}

// Dither: a soft gradient of light drawn with a 4x4 ordered pattern of dots, like an old
// screen with few colours. The light drifts and brightens on the beat.
static float3 dither(float2 p, float t, float aspect, constant Uniforms &u) {
    const float bayer[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
    float2 pixel = floor(p * u.size / 3.0);
    int index = int(fmod(pixel.y, 4.0)) * 4 + int(fmod(pixel.x, 4.0));
    float threshold = (bayer[index] + 0.5) / 16.0;
    float2 q = float2(p.x * aspect, p.y);
    float2 c = float2(aspect * (0.5 + 0.25 * sin(t * 0.05)), 0.95 + 0.05 * cos(t * 0.07));
    float light = exp(-length(q - c) * 2.2) * (0.95 + 0.3 * u.kick) + 0.08 * fbm(q * 2.0 + t * 0.05);
    float on = step(threshold, light);
    float3 tint = mix(u.second, warm(u.first), smoothstep(0.3, 0.9, light));
    return tint * on * (0.35 + 0.65 * smoothstep(0.0, 0.6, light));
}

// Ember: a warm glow blooming up from below the screen, soft vertical streaks in it, grainy.
// It swells on the beat.
static float3 ember(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 d = float2((p.x - 0.5 - 0.08 * sin(t * 0.05)) * aspect * 0.6, p.y - 1.05);
    float r = length(d);
    float bloom = exp(-r * (1.7 - 0.25 * u.kick));
    float streaks = 0.75 + 0.25 * noise(float2(p.x * 9.0, t * 0.15));
    float3 col = mix(u.second * 0.5, u.first, smoothstep(0.2, 0.7, bloom));
    col = mix(col, warm(u.first), smoothstep(0.55, 0.95, bloom));
    return col * bloom * streaks * (1 + 0.5 * grain(p, t, u));
}

// Swirl: petals of the album colours turning round a bright centre, fading toward the edges.
static float3 swirl(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2((p.x - 0.5) * aspect, p.y - 0.52);
    float r = length(q), a = atan2(q.y, q.x);
    float turn = t * 0.12 + u.step * 0.25;
    float petals = 0.5 + 0.5 * sin(a * 5.0 + r * 5.0 - turn);
    float third = 0.5 + 0.5 * sin(a * 3.0 - r * 3.0 + turn * 0.7);
    float3 col = mix(u.second, u.first, petals);
    col = mix(col, float3(u.second.z, u.first.x, u.second.y), third * 0.4);
    col = mix(col, warm(u.first), exp(-r * 9.0));
    return col * exp(-r * 1.8) * (0.45 + 0.55 * petals) * (1 + 0.5 * grain(p, t, u));
}

// Lines: the same slow shape as Halftone, drawn in fine lines that thicken where it's bright,
// like an engraving. They thicken further on the beat.
static float3 lines(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y);
    float shape = smoothstep(0.3, 0.9, fbm(q * 1.3 + float2(-t * 0.04, t * 0.03) + u.step * 0.04));
    shape = max(shape, blob(q, float2(aspect * (0.45 + 0.3 * cos(t * 0.06)), 0.5 + 0.2 * sin(t * 0.05)), 0.3));
    float row = fract((q.y + 0.08 * q.x) * 38.0) - 0.5;
    float thick = 0.48 * shape * (1 + 0.2 * u.kick);
    float line = smoothstep(thick, thick - 0.12, abs(row));
    return mix(u.second, warm(u.first), shape) * line;
}

// Pixels: a slow gradient in big square pixels with thin gaps, a few in four steps of colour.
// On each beat a scattering of pixels lights up and fades.
static float3 pixels(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y) * 16.0;
    float2 cell = floor(q), f = fract(q);
    float v = fbm(cell / 16.0 * 1.4 + float2(t * 0.04, -t * 0.03));
    v = smoothstep(0.3, 0.8, v);
    v = floor(v * 4.0) / 4.0;
    float pop = step(0.9, hash(cell + floor(u.step) * 3.7)) * (1 - fract(u.step));
    float gap = step(0.06, f.x) * step(0.06, f.y);
    float3 col = mix(u.second * 0.35, warm(u.first), v) * (0.25 + 0.75 * v);
    return (col + warm(u.first) * pop * 0.8) * gap;
}

// Plasma: overlapping waves of colour in a few hard bands, like an old demo. Each beat moves
// the bands one step along.
static float3 plasma(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y);
    float s = t * 0.35 + u.step * 0.3;
    float v = sin(q.x * 6.0 + s) + sin(q.y * 5.0 - s * 0.8) + sin((q.x + q.y) * 4.0 + s * 0.6)
            + sin(length(q - float2(aspect * 0.5, 0.5)) * 9.0 - s);
    float band = floor((0.5 + 0.5 * sin(v * 1.6)) * 6.0) / 5.0;
    float3 col = mix(u.second * 0.4, u.first, band);
    col = mix(col, warm(u.first), step(0.99, band) * 0.6);
    return col * (0.3 + 0.7 * band);
}

// The edges between drifting cells: bright where two cells meet, as light does on the
// floor of a pool.
static float cellEdges(float2 q, float t) {
    float2 cell = floor(q), f = fract(q);
    float first = 8.0, second = 8.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float2 o = float2(x, y);
            float h = hash(cell + o);
            float2 point = o + 0.5 + 0.4 * float2(sin(t * 0.6 + h * 6.28), cos(t * 0.5 + h * 9.1));
            float d = length(f - point);
            if (d < first) { second = first; first = d; } else if (d < second) { second = d; }
        }
    }
    return 1.0 - smoothstep(0.0, 0.12, second - first);
}

// Caustics: light rippling on the floor of a pool, a web of bright lines over deep colour.
// The ripples quicken on the beat.
static float3 caustics(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y) * 5.0;
    float s = t * 0.5 + u.step * 0.3;
    float2 warp = float2(fbm(q * 0.4 + s * 0.1), fbm(q * 0.4 + 3.1 - s * 0.1)) * 1.2;
    float web = cellEdges(q + warp, s) * 0.8 + cellEdges(q * 1.6 - warp, s * 1.2) * 0.45;
    float3 deep = mix(u.second * 0.35, u.second * 0.12, p.y);
    return deep + mix(u.second, warm(u.first), 0.55) * web * (0.6 + 0.4 * u.kick);
}

// Deep space: a band of nebula brushed across the sky from low left to high right, a few
// stars, and streaks rushing out from the middle that surge forward on every beat.
static float3 space(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y);
    float2 dir = normalize(float2(aspect, -0.6)), across = float2(-dir.y, dir.x);
    float2 o = q - float2(0, 0.8);
    float a = dot(o, dir), b = dot(o, across);
    float brush = fbm(float2(a * 2.0 - t * 0.01, b * 10));
    float wide = 0.15 + 0.07 * fbm(float2(a * 1.4, t * 0.02));
    float band = exp(-b * b / (wide * wide)) * (0.3 + 0.9 * brush);
    float3 sky = mix(u.second, u.first, smoothstep(0.3, 0.7, fbm(q * 1.5 + 3.0)));
    float3 col = sky * band + u.second * 0.08;  // never quite black: deep night

    float2 d = q - float2(0.5 * aspect, 0.5);
    float r = length(d), lanes = 160;
    float s = (atan2(d.y, d.x) / 6.2831853 + 0.5) * lanes;
    float h = hash(float2(floor(s), 4.3));
    float travel = fract(h * 13.7 + t * (0.03 + 0.05 * h) + u.step * 0.04);
    float head = 0.06 + travel * travel * 1.2, len = 0.015 + 0.25 * travel * travel;
    float width = abs(fract(s) - 0.5) * r * 6.2831853 / lanes * u.size.y;  // pixels from the lane's middle
    float streak = smoothstep(1.4, 0.2, width) * smoothstep(head - len, head, r) * step(r, head) * step(0.45, h);
    col += mix(float3(1), warm(u.first), step(0.85, h)) * streak * travel * 1.6;
    col += float3(1.0, 0.95, 0.85) * specks(q, 40, t) * 0.8;
    return col;
}

// Aurora: curtains of light hanging from wavy lines, streaked top to bottom, stars above.
// The curtains shift a little on each beat.
static float3 aurora(float2 p, float t, float aspect, constant Uniforms &u) {
    float3 col = 0;
    float x = p.x * aspect;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float edge = 0.22 + 0.13 * fi + 0.07 * sin(x * 1.7 + t * 0.25 + fi * 2.0 + u.step * 0.15)
                   + 0.04 * sin(x * 4.3 - t * 0.4 + fi) + 0.05 * (fbm(float2(x * 2.0, t * 0.1 + fi)) - 0.5);
        float d = p.y - edge;  // the curtain hangs below its edge, brightest along it
        float curtain = d < 0.0 ? exp(-d * d / 0.003) : exp(-d * (5.0 + 2.0 * fi));
        float rays = 0.5 + 0.5 * noise(float2(x * 14.0 + t * 0.4 + fi * 10.0, fi * 3.0));
        float sway = 0.6 + 0.4 * fbm(float2(x * 1.5 - t * 0.05, fi));  // brighter and dimmer along its length
        col += mix(u.first, u.second, fi * 0.5) * curtain * rays * sway * 0.75 * (0.9 + 0.5 * u.kick);
    }
    col += float3(1.0, 0.95, 0.85) * specks(float2(x, p.y), 30, t) * 0.5 * smoothstep(0.5, 0.1, p.y);
    return col;
}

// Tunnel: rings of light rushing out of the middle, one ring further on every beat.
static float3 tunnel(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 d = float2((p.x - 0.5) * aspect, p.y - 0.5);
    float r = length(d), a = atan2(d.y, d.x);
    float z = 0.25 / max(r, 0.015);  // depth
    float travel = z * 4.0 + t * 1.2 + u.step * 0.3;
    float ring = smoothstep(0.75, 1.0, abs(fract(travel) * 2.0 - 1.0)) * smoothstep(0.0, 0.08, r);  // too fine to draw at the far end
    float spokes = smoothstep(0.93, 1.0, abs(fract(a / 6.2831853 * 18.0) * 2.0 - 1.0)) * 0.35;
    float3 tint = mix(u.second, u.first, 0.5 + 0.5 * sin(floor(travel) * 1.7));
    float fade = smoothstep(0.03, 0.3, r);  // a dark heart, the far end
    return tint * (ring + spokes) * fade * (1.0 + 0.5 * u.kick);
}

// Horizon: a striped sun setting behind a glowing grid that rolls toward you, a row a beat.
static float3 horizon(float2 p, float t, float aspect, constant Uniforms &u) {
    float h = 0.6;
    float2 s = float2((p.x - 0.5) * aspect, p.y - 0.4);
    float sun = smoothstep(0.21, 0.2, length(s));
    float slits = step(0.0, sin(p.y * 95.0 - t * 1.2));
    sun *= mix(1.0, slits, smoothstep(0.38, 0.55, p.y)) * step(p.y, h);
    float3 col = mix(warm(u.first), u.first, smoothstep(0.2, 0.55, p.y)) * sun * 1.2;
    col += u.second * exp(-abs(p.y - h) * 14.0) * 0.7;  // haze on the horizon
    if (p.y > h) {
        float depth = p.y - h;
        float z = 0.1 / depth;
        float x = (p.x - 0.5) * aspect * z;
        float across = smoothstep(0.88, 1.0, abs(fract(z * 4.0 + t * 1.0 + u.step * 0.3) * 2.0 - 1.0));
        float along = smoothstep(0.9, 1.0, abs(fract(x * 10.0) * 2.0 - 1.0));
        float near = smoothstep(0.0, 0.2, depth);  // fine lines far away blur into the haze
        col = u.second * 0.12 + mix(u.first, u.second, 0.5) * max(across, along) * near * (1.0 + 0.5 * u.kick) * 1.3;
    }
    return col;
}

// Marble: ink folding into itself, slow and liquid, with bright veins that flare on the hit.
static float3 marble(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y) * 1.6;
    float2 a = float2(fbm(q + t * 0.03), fbm(q + 5.2 - t * 0.025));
    float2 b = float2(fbm(q + 3.0 * a + 1.7 + u.step * 0.04), fbm(q + 3.0 * a + 9.2));
    float f = fbm(q + 3.0 * b);
    float vein = smoothstep(0.44, 0.49, abs(fract(f * 5.0 + t * 0.02) - 0.5));  // thin lines where the bands meet
    float3 col = mix(u.second * 0.25, u.first * 0.8, smoothstep(0.45, 0.8, f));
    col *= 0.25 + 0.75 * smoothstep(0.35, 0.75, b.x);
    col += warm(u.first) * vein * 0.6 * (1.0 + 0.6 * u.kick);
    return col;
}

// Bokeh: soft discs of out-of-focus light drifting up, some swelling on the beat.
static float3 bokeh(float2 p, float t, float aspect, constant Uniforms &u) {
    float2 q = float2(p.x * aspect, p.y);
    float3 col = 0;
    for (int i = 0; i < 26; i++) {
        float fi = float(i);
        float h1 = hash(float2(fi, 1.3)), h2 = hash(float2(fi, 7.1)), h3 = hash(float2(fi, 3.7));
        float2 c = float2((fract(h1 + t * 0.008 * (0.5 + h3)) * 1.2 - 0.1) * aspect,
                          fract(h2 - t * 0.012 * (0.3 + h1)) * 1.3 - 0.15);
        float r = (0.04 + 0.1 * h3) * (1.0 + 0.25 * u.kick * step(0.6, h2));
        float d = length(q - c);
        float disc = smoothstep(r, r * 0.88, d) * (0.55 + 0.45 * smoothstep(r * 0.5, r, d));  // a brighter rim
        col += mix(u.first, u.second, h3) * disc * 0.4;
    }
    return col;
}

// Waves: lines of light running across like sound on a scope, swinging on each beat.
static float3 waves(float2 p, float t, float aspect, constant Uniforms &u) {
    float3 col = 0;
    for (int i = 0; i < 7; i++) {
        float fi = float(i), k = fi / 6.0;
        float y = 0.5 + (k - 0.5) * 0.45
                + 0.09 * sin(p.x * aspect * (2.0 + fi * 0.45) + t * (0.4 + 0.08 * fi) + u.step * 0.6) * sin(p.x * 3.14159);
        float d = p.y - y;
        float line = exp(-d * d / 0.00003) + exp(-d * d / 0.002) * 0.25;
        col += mix(u.first, u.second, k) * line * (0.8 + 0.6 * u.kick);
    }
    return col;
}

static float3 scene(float2 p, float t, float aspect, constant Uniforms &u) {
    switch (u.style) {  // the order of StageVisual's cases
        case 1: return beads(p, aspect, u);
        case 2: return drops(p, t, aspect, u);
        case 3: return prism(p, t, u);
        case 4: return halftone(p, t, aspect, u);
        case 5: return space(p, t, aspect, u);
        case 6: return aurora(p, t, aspect, u);
        case 7: return tunnel(p, t, aspect, u);
        case 8: return horizon(p, t, aspect, u);
        case 9: return marble(p, t, aspect, u);
        case 10: return bokeh(p, t, aspect, u);
        case 11: return waves(p, t, aspect, u);
        case 12: return halo(p, t, aspect, u);
        case 13: return beam(p, t, aspect, u);
        case 14: return flare(p, t, aspect, u);
        case 15: return dither(p, t, aspect, u);
        case 16: return ember(p, t, aspect, u);
        case 17: return swirl(p, t, aspect, u);
        case 18: return lines(p, t, aspect, u);
        case 19: return pixels(p, t, aspect, u);
        case 20: return plasma(p, t, aspect, u);
        case 21: return caustics(p, t, aspect, u);
        default: return silk(p, t, aspect, u);
    }
}

fragment float4 stageVisualFragment(Out in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 p = in.uv;
    float aspect = u.size.x / max(u.size.y, 1.0);
    float t = u.time;
    // Each colour a little apart, as through a cheap lens; a little more on the hit.
    float split = 0.004 + 0.004 * u.kick;
    float3 col;
    col.r = scene(p + float2(split, 0), t, aspect, u).r;
    col.g = scene(p, t, aspect, u).g;
    col.b = scene(p - float2(split, 0), t, aspect, u).b;
    // At most 30% brighter on a hit: under the luminance cap that's far below a flash.
    col *= 1 + 0.3 * u.kick;
    // Deep blacks and full colour, like light on film rather than haze.
    float grey = dot(col, float3(0.299, 0.587, 0.114));
    col = max(mix(float3(grey), col, 1.45), 0);
    col = pow(col, 1.5) * 1.6;

    // Film: scan lines, vignette, grain.
    col *= 0.94 + 0.06 * sin(in.position.y * 1.7);
    float2 v = p - 0.5;
    col *= 1 - dot(v, v) * 1.1;
    col += (hash(in.position.xy + fract(t * 7.3) * 100) - 0.5) * 0.05;
    col = max(col, 0);

    // Never brighter than the type allows: white words keep 4.5:1, unsung ones 3:1.
    float3 linear = pow(col, 2.2);
    float luminance = dot(linear, float3(0.2126, 0.7152, 0.0722));
    if (luminance > u.maxLuminance) linear *= u.maxLuminance / luminance;
    return float4(pow(linear, 1 / 2.2), 1);
}
"""#
