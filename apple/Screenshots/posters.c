// Posters of films that don't exist, for the pictures of the app: posters ID W H OUT.raw   (a wide H gives the same scene as a backdrop)
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { float r, g, b; } C;
static inline C c3(float r, float g, float b) { return (C){ r, g, b }; }
static inline C mix(C a, C b, float t) { return c3(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t); }
static inline C mul(C a, float k) { return c3(a.r * k, a.g * k, a.b * k); }
static inline C add(C a, C b) { return c3(a.r + b.r, a.g + b.g, a.b + b.b); }
static inline float cl(float x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
static inline float ss(float a, float b, float x) { float t = cl((x - a) / (b - a)); return t * t * (3 - 2 * t); }
static inline float h2(int x, int y) { uint32_t n = (uint32_t)x * 374761393u + (uint32_t)y * 668265263u; n = (n ^ (n >> 13)) * 1274126177u; return ((n ^ (n >> 16)) & 0xffffff) / 16777215.0f; }
static float noise(float x, float y) {
    int ix = (int)floorf(x), iy = (int)floorf(y); float fx = x - ix, fy = y - iy;
    fx = fx * fx * fx * (fx * (fx * 6 - 15) + 10); fy = fy * fy * fy * (fy * (fy * 6 - 15) + 10);
    float a = h2(ix, iy), b = h2(ix + 1, iy), c = h2(ix, iy + 1), d = h2(ix + 1, iy + 1);
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy;
}
static float fbm(float x, float y, int o) { float s = 0, a = .5f, n = 0; for (int i = 0; i < o; i++) { s += a * noise(x, y); n += a; x = x * 2.03f + 17.3f; y = y * 2.01f + 9.1f; a *= .5f; } return s / n; }
static float rid(float x, float y, int o) { float s = 0, a = .5f, n = 0; for (int i = 0; i < o; i++) { float k = 1 - fabsf(2 * noise(x, y) - 1); s += a * k * k; n += a; x = x * 2.07f + 11.7f; y = y * 2.03f + 5.3f; a *= .48f; } return s / n; }
static inline float len(float x, float y) { return sqrtf(x * x + y * y); }
static C ramp(float t, int n, const C *c, const float *p) { if (t <= p[0]) return c[0]; for (int i = 1; i < n; i++) if (t < p[i]) return mix(c[i - 1], c[i], ss(p[i - 1], p[i], t)); return c[n - 1]; }
static float seg(float x, float y, float ax, float ay, float bx, float by) { float vx = bx - ax, vy = by - ay, t = cl(((x - ax) * vx + (y - ay) * vy) / (vx * vx + vy * vy)); return len(x - ax - vx * t, y - ay - vy * t); }
static C stars(float u, float v, float cell, float many, int seed, float power) {
    C c = { 0, 0, 0 }; int ix = (int)floorf(u / cell), iy = (int)floorf(v / cell);
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        int X = ix + i, Y = iy + j; float r = h2(X * 3 + seed, Y * 5 + 1); if (r > many) continue;
        float px = (X + h2(X + seed, Y * 7 + 3)) * cell, py = (Y + h2(X * 11 + 5, Y + seed)) * cell, b = powf(h2(X * 13 + seed, Y * 17 + 9), 7) * 2.6f + .10f, d = len(u - px, v - py);
        float s = .00042f + .00036f * cl(b); float g = expf(-(d * d) / (s * s)) * b * power, w = h2(X + 77, Y + 31);
        c = add(c, mul(mix(c3(.75f, .86f, 1.2f), c3(1.2f, .95f, .75f), w), g));
        if (b > 1.1f) c = add(c, mul(c3(.6f, .75f, 1.f), expf(-d * 330) * .16f * b * power));
    }
    return c;
}
static float pine(float u, float v, float x, float foot, float tall, float wide) {
    float f = (v - (foot - tall)) / tall; if (f < 0 || f > 1.02f) return 0;
    float dx = fabsf(u - x), saw = f * 12 + noise(x * 90, f * 14) * .9f; saw -= floorf(saw);
    float half = tall * wide * powf(f, .85f) * (.42f + .58f * saw) + .0006f; if (f > .93f) half = tall * .018f;
    return ss(half + .0008f, half - .0008f, dx);
}
static float U = .667f;   // the width of the picture, its height being 1
// A mast of lattice with its lights.
static float lattice(float u, float v, float x, float top, float foot, float w0, float w1) {
    if (v < top - .03f || v > foot) return 0;
    float a = 0, f = (v - top) / (foot - top), t = .00075f;
    if (v < top) return ss(t * 1.2f, t * .2f, fabsf(u - x)) ;
    float w = w0 + (w1 - w0) * f, dx = u - x;
    a = fmaxf(a, ss(t * 1.7f, t * .5f, fabsf(fabsf(dx) - w)));
    // The cross pieces: squares that grow with the width.
    float k = logf(w0 + (w1 - w0) * f) * (1.f / logf(1.10f)), q = k - floorf(k);
    if (fabsf(dx) < w) {
        float e = (dx / w + 1) * .5f; a = fmaxf(a, ss(.16f, .05f, fabsf(q - e))); a = fmaxf(a, ss(.16f, .05f, fabsf(q - 1 + e))); a = fmaxf(a, ss(.09f, .02f, fminf(q, 1 - q)));
    }
    return cl(a);
}
static C beacon(float u, float v, float x, float y, float p) { float d = len(u - x, v - y); return add(mul(c3(1.f, .10f, .07f), (expf(-d * 26) * .55f + expf(-d * 90) * 1.5f) * p), mul(c3(6.f, 2.6f, 2.2f), expf(-d * d / (.0022f * .0022f)) * p)); }

#define MAST (U > 1 ? .356f : .097f)   /* in a wide picture it stands to the right, clear of the poster in front */
static C signal(float u, float v) {
    static const C s[5] = { { .004f, .010f, .030f }, { .008f, .030f, .072f }, { .016f, .085f, .150f }, { .06f, .20f, .27f }, { .50f, .40f, .30f } }; static const float p[5] = { 0, .28f, .52f, .68f, .80f };
    float X = u - U * .5f + .333f, e = v + .05f * (X - .33f);
    C c = ramp(e, 5, s, p);
    float ax = (X - .02f) * .74f + (v - .02f) * -.67f - .06f, along = (X * .67f + v * .74f), n = fbm(X * 7 + 3, v * 7 + 1, 6), m = fbm(X * 15 + 9, v * 15 + 4, 5);
    float band = expf(-ax * ax / .0125f), core = expf(-ax * ax / .0030f), dust = ss(.46f, .66f, m) * expf(-ax * ax / .0022f);
    float fade = ss(.74f, .30f, v);
    c = add(c, mul(c3(.10f, .20f, .40f), band * (.25f + 1.1f * n * n) * fade)); c = add(c, mul(c3(.62f, .50f, .52f), core * n * n * 1.05f * (1 - .85f * dust) * fade * (1 - .3f * along)));
    c = add(c, mul(stars(u, v, .021f, .42f, 11, 1.f), fade)); c = add(c, mul(stars(u, v, .0072f, .16f + .60f * band, 23, .42f), fade));
    float base[4] = { .700f, .745f, .795f, .880f }, amp[4] = { .135f, .125f, .100f, .060f }, fr[4] = { 3.1f, 4.0f, 4.6f, 2.0f };
    for (int i = 0; i < 4; i++) {
        float h = base[i] - amp[i] * (rid(X * fr[i] + i * 5.7f, i * 3.1f + 2, 6) * 1.25f - .25f) - (i == 3 ? .075f * expf(-(X - .333f - MAST) * (X - .333f - MAST) / .030f) : 0);
        float in = ss(h - .0008f, h + .0010f, v); if (in <= 0) continue;
        C haze = c3(.115f, .215f, .255f), rock = c3(.004f, .011f, .020f); float d = i / 3.f, mist = expf(-(base[i] + .03f - v) * 22) * (1 - d) * .55f;
        float snow = i < 3 ? ss(.05f, .0f, v - h) * ss(.38f, .66f, fbm(X * 46 + i * 3, v * 70, 4)) * (1 - d * .55f) * .17f : 0;
        C k = mix(haze, rock, cl(.42f + d * .58f - mist)); k = add(k, mul(c3(.30f, .46f, .60f), snow));
        c = mix(c, k, in);
    }
    float x = U * .5f + MAST, foot = .802f, top = .255f;
    for (int i = 0; i < 2; i++) for (int q = -1; q <= 1; q += 2) { float d = seg(u, v, x, i ? .53f : .36f, x + q * (i ? .15f : .21f), .855f); c = mix(c, c3(.05f, .09f, .11f), ss(.0011f, .0002f, d) * .65f); }
    c = mix(c, c3(.006f, .010f, .014f), lattice(u, v, x, top, foot, .0032f, .0150f));
    c = add(c, beacon(u, v, x, top - .028f, 1.25f)); c = add(c, beacon(u, v, x - .0075f, .44f, .62f)); c = add(c, beacon(u, v, x + .0118f, .62f, .5f));
    // The hut beside it, with somebody still up.
    float hx = u - (x + .050f), hy = v - .806f; float roof = .020f - .0085f * ss(0, .021f, fabsf(hx));
    if (fabsf(hx) < .021f && hy > -roof && hy < .02f) c = c3(.005f, .009f, .013f);
    float wn = ss(.0050f, .0038f, fabsf(hx + .004f)) * ss(.0036f, .0026f, fabsf(hy + .0015f)); c = mix(c, c3(4.2f, 2.3f, .85f), wn);
    c = add(c, mul(c3(1.f, .52f, .18f), expf(-len(hx + .004f, hy + .0015f) * 60) * .55f));
    return c;
}
static C moonsky(float u, float v, C top, C mid, C hor, float mx, float my, float R, C tint) {
    C s[3] = { top, mid, hor }; float p[3] = { 0, .34f, .62f }; C c = ramp(v, 3, s, p);
    float d = len(u - mx, v - my); c = add(c, mul(tint, .85f * expf(-d * 5.5f) + .7f * expf(-fmaxf(0, d - R) * 22)));
    c = add(c, mul(stars(u, v, .015f, .4f, 41, .8f), ss(.10f, .34f, d) * ss(.55f, .2f, v)));
    if (d < R + .001f) { float n = fbm((u - mx) / R * 2.2f + 7, (v - my) / R * 2.2f + 3, 5), k = ss(R + .0007f, R - .0007f, d), z = sqrtf(cl(1 - d * d / (R * R))); c = mix(c, mul(c3(2.0f, 1.86f, 2.0f), (.55f + .6f * ss(.36f, .62f, n)) * (.68f + .32f * z)), k); }
    float w = fbm(u * 3 + 5, v * 9 + 2, 4), n = fbm(u * 3.6f + w * 1.4f + 1, v * 15 + w * 2, 6), cov = ss(.50f, .74f, n) * ss(.03f, .15f, v) * .93f, lit = expf(-d * 5.2f);
    return mix(c, add(mul(mid, .34f), mul(tint, lit * 1.5f * (.35f + n))), cov * .85f);
}
static float hull(float x, float y, float L, float hgt) { if (x < -L || x > L || y > hgt) return 0; float t = x / L, up = -hgt * (.10f + .42f * t * t), w = L * powf(cl(1 - y / hgt), .33f) * (y > 0 ? 1 : 1); return ss(-.0005f, .0005f, y - up) * ss(.0008f, -.0008f, fabsf(x) - (y > 0 ? w : L)); }
static C lamp(float u, float v, float x, float y, float p) { float d = len(u - x, v - y); return add(mul(c3(1.f, .50f, .16f), (expf(-d * 24) * .30f + expf(-d * 85) * 1.0f) * p), mul(c3(5.f, 3.4f, 1.7f), expf(-d * d / (.0028f * .0028f)) * p)); }
#define HB .612f
static C harbour_up(float u, float v) {
    float X = u - U * .5f + .333f;
    C c = moonsky(X, v, c3(.012f, .008f, .040f), c3(.050f, .024f, .120f), c3(.24f, .11f, .30f), .245f, .245f, .080f, c3(.40f, .25f, .62f));
    float h = HB - .028f - .055f * fbm(X * 3.4f + 2, 4, 5) * ss(.75f, .1f, X); c = mix(c, c3(.042f, .022f, .075f), ss(h - .001f, h + .001f, v));
    float h3 = HB - .010f - .075f * ss(.36f, .72f, X) * fbm(X * 6 + 9, 2, 5); float in = ss(h3 - .001f, h3 + .001f, v); c = mix(c, c3(.022f, .013f, .042f), in);
    for (int i = 0; i < 26; i++) { float x = .40f + .36f * h2(i, 5), y = HB - .004f - .035f * h2(i, 9) * ss(.38f, .7f, x), d = len(X - x, v - y); c = add(c, mul(i % 5 ? c3(1.f, .55f, .2f) : c3(.6f, .7f, 1.f), expf(-d * d / 1.6e-6f) * 2.2f + expf(-d * 180) * .25f)); }
    return c;
}
static C harbour(float u, float v) {
    float X = u - U * .5f + .333f; C c;
    if (v < HB) c = harbour_up(u, v);
    else {
        float d = v - HB, z = 1.f / (d + .010f), w = (noise(u * z * .8f, z * 2.3f) - .5f) * .8f + (noise(u * z * 2.4f + 9, z * 6.1f) - .5f) * .6f + (noise(u * 40, d * 330) - .5f) * .55f;
        C r = harbour_up(u + w * d * .10f, fmaxf(.0f, HB - d * 1.0f - w * d * .5f)); c = add(mul(r, .40f + .4f * powf(1 - cl(d * 2.2f), 2)), c3(.006f, .004f, .014f));
        float dx = (X - .245f) / (.030f + d * .33f), g = ss(.50f, .76f, .5f * noise(u * z * .8f, z * 2.3f) + .5f * noise(u * z * 2.4f + 9, z * 6.1f) + .08f * expf(-dx * dx)); c = add(c, mul(c3(1.15f, .85f, 1.6f), expf(-dx * dx) * (g * 1.1f + .10f) * (1 - 1.4f * cl(d))));
        // Lamps lie on the water as long streaks.
        for (int i = 0; i < 3; i++) { float x = .428f + i * .082f, k = expf(-powf((X - x + w * .012f) / (.0045f + d * .03f), 2)) * expf(-d * 7) * (.35f + 1.1f * noise(u * 60, d * 260)); c = add(c, mul(c3(1.6f, .75f, .22f), k)); }
    }
    // The pier on the right, on its posts.
    float py = .668f + .010f * (X - .4f), deck = ss(.0012f, 0, fabsf(v - py) - .0042f) * ss(.355f, .358f, X); float k = deck;
    for (int i = 0; i < 9; i++) { float x = .366f + i * .041f; k = fmaxf(k, ss(.0010f, 0, fabsf(X - x) - .0024f) * ss(py - .002f, py, v) * ss(.735f + .02f * h2(i, 3), .725f, v)); }
    for (int i = 0; i < 3; i++) { float x = .428f + i * .082f; k = fmaxf(k, ss(.0008f, 0, fabsf(X - x) - .0009f) * ss(py - .062f, py - .060f, v) * ss(py + .002f, py, v)); }
    float rail = ss(.0008f, 0, fabsf(v - py + .019f) - .0005f) * ss(.358f, .360f, X); k = fmaxf(k, rail * .9f);
    for (int i = 0; i < 18; i++) { float x = .36f + i * .0205f; k = fmaxf(k, ss(.0008f, 0, fabsf(X - x) - .0005f) * ss(py - .019f, py - .018f, v) * ss(py, py - .001f, v) * .9f); }
    c = mix(c, c3(.007f, .005f, .014f), cl(k));
    for (int i = 0; i < 3; i++) c = add(c, lamp(X, v, .428f + i * .082f, .668f + .010f * (.028f + i * .082f) - .064f, .85f));
    // A boat at anchor.
    float bx = X - .165f, by = v - .690f, b = hull(bx, by, .056f, .0135f); b = fmaxf(b, ss(.0009f, 0, fabsf(bx + .004f) - .0008f) * ss(-.148f, -.147f, by) * ss(.002f, 0, by)); b = fmaxf(b, ss(.0008f, 0, seg(bx, by, -.004f, -.146f, .052f, -.006f) - .0003f) * .8f); b = fmaxf(b, ss(.0008f, 0, seg(bx, by, -.004f, -.146f, -.053f, -.006f) - .0003f) * .8f);
    b = fmaxf(b, ss(.0010f, 0, fabsf(bx - .004f) - .020f) * ss(-.0165f, -.0155f, by) * ss(.001f, 0, by)); b = fmaxf(b, ss(.0012f, 0, seg(bx, by, .0f, -.020f, .046f, -.0245f) - .0022f));
    c = mix(c, c3(.008f, .005f, .016f), cl(b)); for (int i = 0; i < 2; i++) c = mix(c, c3(3.4f, 1.8f, .6f), ss(.0034f, .0026f, fabsf(bx + .004f - i * .015f)) * ss(.0026f, .0018f, fabsf(by + .0105f)));
    c = add(c, mul(c3(1, .5f, .15f), expf(-len(bx, by + .010f) * 48) * .30f));
    float rf = hull(bx + (noise(u * 30, v * 300) - .5f) * .008f, -(by - .027f) * .8f, .050f, .011f); c = mix(c, c3(.008f, .005f, .016f), rf * .55f * (v > .7035f));
    return c;
}
static C orbit(float u, float v) {
    float X = u - U * .5f + .333f, px = .10f, py = 1.52f, R = .98f, r = len(X - px, v - py), sx = .435f, sy = py - sqrtf(R * R - (.435f - .10f) * (.435f - .10f)) - .004f;
    float d = len(X - sx, v - sy), side = expf(-d * 2.6f);
    C c = add(c3(.006f, .005f, .010f), mul(c3(.10f, .035f, .02f), expf(-d * 3.2f)));
    float n = fbm(X * 4 + 2, v * 4 + 8, 6); c = add(c, mul(c3(.16f, .045f, .03f), n * n * .7f * ss(.65f, .1f, v)));
    c = add(c, mul(stars(u, v, .024f, .40f, 71, 1.f), 1 - .97f * expf(-d * 2.6f))); c = add(c, mul(stars(u, v, .0085f, .30f, 83, .40f), 1 - .97f * expf(-d * 2.6f)));
    float out = r - R;
    if (out > 0) { c = add(c, mul(c3(1.5f, .52f, .15f), expf(-out / .013f) * (.16f + 1.5f * side))); c = add(c, mul(c3(.8f, .20f, .07f), expf(-out / .055f) * (.05f + .8f * side))); }
    float in = ss(.0008f, -.0008f, out);
    if (in > 0) {
        float dep = -out, a = atan2f(X - px, py - v), q = sqrtf(dep * 2) ; float cx = a * 9, cy = q * 7, w = fbm(cx + 3, cy + 1, 4), cloud = ss(.44f, .72f, fbm(cx * 1.6f + w * 1.5f, cy * 3.2f + w, 6));
        C s = mix(c3(.030f, .012f, .010f), c3(1.15f, .42f, .17f), cloud * .85f); s = mul(s, (.05f + 1.7f * side) * expf(-dep * 5.5f));
        s = add(s, mul(c3(1.6f, .60f, .20f), expf(-dep / .010f) * (.10f + 1.4f * side))); s = add(s, mul(c3(.9f, .26f, .09f), expf(-dep / .05f) * (.03f + .6f * side)));
        // Cities on the dark side.
        float ct = ss(.70f, .95f, noise(cx * 30, cy * 34)) * ss(.52f, .68f, fbm(cx * 3 + 8, cy * 3 + 4, 4)); s = add(s, mul(c3(1.2f, .60f, .22f), ct * .75f * (1 - cloud) * ss(.12f, .5f, d) * ss(.01f, .06f, dep)));
        c = mix(c, s, in);
    }
    c = add(c, mul(c3(1.4f, .72f, .32f), expf(-d * 9) * .85f)); c = add(c, mul(c3(7, 5.4f, 3.6f), expf(-d * d / (.011f * .011f)))); c = add(c, mul(c3(2.4f, 1.6f, .9f), expf(-d * 42)));
    float st = expf(-fabsf(v - sy) * 330) * expf(-fabsf(X - sx) * 5.0f); c = add(c, mul(c3(1.4f, .66f, .30f), st * .85f));
    // The ship: a thread of light round the planet.
    float R2 = R + .150f, q = len(X - px + .05f, v - py + .02f) - R2, ang = atan2f(X - px + .05f, py - .02f - v), head = .31f, tail = cl((head - ang) / .62f), on = ang < head ? 1 : 0;
    float fade = powf(1 - tail, 2.6f) * on; c = add(c, mul(c3(1.9f, 1.05f, .55f), (expf(-q * q / 1.1e-6f) * 1.5f + expf(-fabsf(q) * 200) * .20f) * fade));
    float hx = px - .05f + sinf(head) * R2, hy = py - .02f - cosf(head) * R2, hd = len(X - hx, v - hy); c = add(c, mul(c3(6, 5, 3.9f), expf(-hd * hd / 6.5e-6f))); c = add(c, mul(c3(1.4f, .8f, .4f), expf(-hd * 70) * .7f)); c = add(c, mul(c3(1.4f, .8f, .4f), expf(-fabsf(v - hy) * 700) * expf(-fabsf(X - hx) * 26) * .8f));
    return c;
}
#define HL .640f
static C lantern_one(C c, float u, float v, float x, float y, float s, float p) {
    float dx = (u - x) / s, dy = (v - y) / s, d = len(dx, dy); if (d > 9) return c;
    c = add(c, mul(c3(1.f, .34f, .10f), (expf(-d * 1.25f) * .30f + expf(-d * .45f) * .035f) * p));
    float w = .50f + .13f * -dy, body = ss(.05f, -.05f, fabsf(dx) - w) * ss(.05f, -.05f, fabsf(dy) - .66f); if (body <= 0) return c;
    float rib = 1 - .16f * ss(.10f, .02f, fabsf(fabsf(dx) - w * .42f)), low = .52f + .75f * ss(-.7f, .7f, dy); C k = mul(mix(c3(1.55f, .42f, .10f), c3(3.4f, 1.75f, .62f), expf(-(dx * dx * 3 + (dy - .35f) * (dy - .35f) * 2.2f))), low * rib);
    return mix(c, mul(k, .35f + .65f * p), body);
}
static C lanterns_up(float u, float v) {
    float X = u - U * .5f + .333f; static const C s[4] = { { .020f, .010f, .040f }, { .105f, .022f, .085f }, { .42f, .090f, .14f }, { 1.05f, .40f, .22f } }; static const float p[4] = { 0, .26f, .50f, .655f };
    C c = ramp(v, 4, s, p); c = add(c, mul(stars(u, v, .016f, .35f, 91, .7f), ss(.36f, .1f, v)));
    float n = fbm(X * 3 + 2, v * 10 + 4, 6); c = mix(c, c3(.13f, .030f, .085f), ss(.52f, .76f, n) * .55f * ss(.02f, .2f, v));
    for (int i = 0; i < 3; i++) { float h = HL - .012f - (.120f - .032f * i) * rid(X * (2.6f + i) + i * 4.4f + 1, 6 + i, 5) * (i == 2 ? .45f + .8f * fabsf(X - .36f) * 2 : 1), in = ss(h - .001f, h + .001f, v); C k = mix(c3(.36f, .090f, .13f), c3(.030f, .010f, .034f), i * .5f); k = mix(k, c3(.80f, .28f, .18f), expf(-(HL - v) * 40) * (.45f - .2f * i)); c = mix(c, k, in); }
    for (int i = 0; i < 46; i++) { float z = h2(i, 21), x = h2(i * 3, 8) * 1.02f - .18f + (U > 1 ? (h2(i, 77) - .5f) * 1.2f : 0), s_ = .0045f + .0070f * z * z, y = .57f - .46f * powf(h2(i * 5, 13), .8f) * (.55f + .45f * z); c = lantern_one(c, X, v, x, y, s_, .55f + .35f * z); }
    return c;
}
static C lanterns(float u, float v) {
    C c; float X = u - U * .5f + .333f;
    if (v < HL) c = lanterns_up(u, v); else { float d = v - HL, z = 1.f / (d + .012f), w = (noise(u * z * .8f + 3, z * 2.0f) - .5f) * .7f + (noise(u * z * 2.2f, z * 5.3f) - .5f) * .5f + (noise(u * 44, d * 300) - .5f) * .4f; c = add(mul(lanterns_up(u + w * d * .10f, fmaxf(0, HL - d - w * d * .42f)), .42f + .40f * powf(1 - cl(d * 2.4f), 2)), c3(.010f, .004f, .014f)); }
    static const float L[5][3] = { { .150f, .205f, .034f }, { .505f, .150f, .026f }, { .345f, .335f, .0215f }, { .600f, .385f, .031f }, { .080f, .455f, .021f } };
    for (int i = 0; i < 5; i++) c = lantern_one(c, X, v, L[i][0], L[i][1], L[i][2], 1.f);
    return c;
}
static C north(float u, float v) {
    float X = u - U * .5f + .333f; static const C s[4] = { { .003f, .008f, .020f }, { .005f, .022f, .040f }, { .012f, .060f, .075f }, { .05f, .15f, .14f } }; static const float p[4] = { 0, .30f, .55f, .70f };
    C c = ramp(v, 4, s, p); c = add(c, stars(u, v, .025f, .40f, 51, .8f)); c = add(c, stars(u, v, .010f, .25f, 57, .35f));
    for (int i = 0; i < 3; i++) {
        float x = X * 1.4f + i * 2.1f, b = (i == 0 ? .470f : i == 1 ? .375f : .27f) + .070f * sinf(x * 5.2f + i * 1.7f) + .10f * (fbm(x * 2.2f, i * 3.f, 4) - .5f) - .10f * (X - .3f), ray = .42f + .95f * powf(fbm(x * 21 + .6f * sinf(v * 5), i * 7 + v * .8f, 4), 1.5f) * 1.7f, fold = .35f + 1.0f * ss(.35f, .7f, fbm(x * 3.1f + 5, i * 9.f, 3)), up = b - v, tall = i == 0 ? .165f : .13f;
        float a = up > 0 ? expf(-up / tall) * ss(0, .016f, up) : expf(up * 120) * .0f; a *= ray * fold * (i == 0 ? 1.15f : i == 1 ? .75f : .45f);
        c = add(c, mul(mix(c3(.10f, 1.05f, .48f), c3(.34f, .16f, .72f), ss(.05f, .30f, up)), a * .62f));
    }
    // Peaks with snow, lit green from above.
    for (int i = 0; i < 2; i++) {
        float fr = i ? 4.4f : 3.0f, B = i ? .725f : .690f, A = i ? .150f : .235f, sd = i * 6.1f + 3.3f;
        #define PK(x) (B - A * (rid((x) * fr + sd, 1.7f + i, 6) * 1.2f - .2f))
        float h = PK(X), in = ss(h - .0008f, h + .0009f, v); if (in <= 0) continue; float dep = v - h;
        float n = fbm(X * 30 + dep * 40, v * 26 - X * 22, 5), slope = (PK(X + .004f) - PK(X - .004f)) / .008f, lit = cl(.5f + slope * .55f + (n - .5f) * 1.5f);
        float rock = ss(.54f, .70f, fbm(X * 60 + 3, v * 34 + dep * 60, 4)) * ss(.0f, .05f, dep) * .75f;
        C k = mix(c3(.018f, .050f, .068f), c3(.24f, .52f, .44f), lit); k = mix(k, c3(.012f, .024f, .032f), rock); k = mix(k, c3(.050f, .15f, .14f), (i ? .20f : .42f) + .5f * ss(.02f, .16f, dep)); c = mix(c, k, in);
    }
    // The plain, and the road north.
    float g0 = .716f + .006f * fbm(X * 9, 3, 3); if (v > g0) {
        float d = v - .705f, z = 1.f / d, sn = fbm(X * z * .8f, z * 1.6f, 4); C g = mul(mix(c3(.030f, .085f, .085f), c3(.11f, .25f, .21f), sn), .55f + .6f * expf(-d * 5)); float rw = d * .62f, off = X - .345f - .050f * sinf(z * .16f) * cl(1.2f - d * 3), rd = ss(rw + .0015f + d * .03f, rw - d * .03f, fabsf(off));
        C r = mul(c3(.022f, .050f, .054f), .8f + .7f * fbm(X * z * 3, z * 9, 3)); float ln = z * .55f; ln -= floorf(ln); float dash = ss(.012f * d * 6 + .0005f, .004f * d * 6, fabsf(off)) * (ln < .45f); r = mix(r, c3(.42f, .52f, .46f), dash * .7f); g = mix(g, r, rd); c = mix(c, g, ss(g0, g0 + .003f, v));
    }
    float k = 0; for (int i = 0; i < 90; i++) { float z = powf(i / 90.f, 1.7f), side = i & 1 ? 1 : -1, d = .017f + .33f * z, x = .345f + side * (d * .74f + .012f + (.05f + .55f * h2(i, 4)) * (d * 1.5f + .02f)), t = d * (.50f + .42f * h2(i, 6)); float q = pine(X, v, x, .705f + d + .004f, t, .165f); if (q > 0) { float f = 1 - z; C t_ = mix(c3(.004f, .011f, .013f), c3(.030f, .080f, .080f), f * f * .8f); c = mix(c, t_, q); k = 1; } } (void)k;
    // One car.
    float cy = .7585f, cx = .3595f; for (int q = -1; q <= 1; q += 2) { float d = len(X - cx - q * .0060f, v - cy); c = add(c, mul(c3(1.f, .07f, .04f), expf(-d * 75) * .85f)); c = add(c, mul(c3(6, 1.5f, 1.0f), expf(-d * d / 2.6e-6f))); }
    float bm = expf(-powf((X - cx + .004f) / .016f, 2)) * ss(cy, cy - .012f, v) * ss(cy - .036f, cy - .010f, v); c = add(c, mul(c3(1.0f, .9f, .66f), bm * .55f));
    return c;
}
#define HG .735f
static C city_up(float u, float v) {
    float X = u - U * .5f + .333f; static const C s[4] = { { .004f, .010f, .024f }, { .010f, .040f, .070f }, { .035f, .15f, .20f }, { .16f, .44f, .50f } }; static const float p[4] = { 0, .30f, .56f, .75f };
    C c = ramp(v, 4, s, p); c = add(c, mul(c3(.10f, .32f, .38f), expf(-len((X - .36f) * 1.6f, v - .60f) * 4.2f) * 1.1f)); c = add(c, mul(c3(.10f, .16f, .18f), fbm(X * 4, v * 7, 5) * .35f * ss(.1f, .6f, v)));
    for (int i = 0; i < 5; i++) {
        float w = .030f + .013f * i, x0 = X / w + i * 7.31f + 40; int k = (int)floorf(x0); float f = x0 - k, r = h2(k, i * 13 + 2), xc = (k + .5f - i * 7.31f - 40) * w + (h2(k, i + 77) > .72f ? (X - (k + .5f - i * 7.31f - 40) * w) * .8f : 0), mid = expf(-powf((xc - .355f) / (.17f + .05f * i), 2)), tall = (.12f + .40f * r * r) * (.42f + .85f * mid) * (i == 4 ? .62f : 1) + (i < 4 && h2(k, i + 90) > .86f ? .10f * mid : 0), in_ = .06f + .10f * h2(k, i + 40), top = HG - tall; 
        float step = h2(k, i + 7) > .5f ? .025f * (.5f + h2(k, i + 8)) : 0, narrow = h2(k, i + 9) * .22f; float edge = v < top + step ? in_ + narrow : in_; float on = ss(edge - .012f, edge + .012f, f) * ss(1 - edge + .012f, 1 - edge - .012f, f) * ss(top - .0006f, top + .0008f, v);
        float spire = h2(k, i + 11) > .62f ? ss(.0010f, .0003f, fabsf(f - .5f) * w) * ss(top - .055f, top - .053f, v) * ss(top + .002f, top, v) : 0; float hz = 1 - i / 4.f; C fog = mul(mix(c3(.05f, .20f, .26f), c3(.20f, .52f, .58f), cl((v - .42f) * 2.6f)), 1.0f), dk = c3(.005f, .016f, .026f);
        C b = mix(dk, fog, .12f + .72f * hz * hz + .22f * hz * ss(.45f, .74f, v));
        // Windows: whole floors at a time, in cold and warm white.
        float gy = v * (340 - 34 * i), gx = f * (9 + 2 * i); int fy = (int)floorf(gy), fx = (int)floorf(gx); float wy = gy - fy, wx = gx - fx, lit = h2(k * 31 + fx + i * 7, fy) < .06f + .34f * powf(h2(fy, k + i * 3), 2.5f) ? 1 : 0; float wn = lit * ss(.10f, .25f, wx) * ss(.92f, .78f, wx) * ss(.22f, .36f, wy) * ss(.90f, .74f, wy); C wc = h2(k * 7 + fx, fy * 3 + i) > .66f ? c3(1.9f, 1.15f, .55f) : c3(.65f, 1.35f, 1.6f);
        b = add(b, mul(wc, wn * (.12f + .50f * (1 - hz)) * (.4f + .8f * h2(fx + k, fy + 5)))); float glass = expf(-powf((f - .22f - .5f * h2(k, i + 60)) / .10f, 2)); b = add(b, mul(c3(.05f, .16f, .20f), glass * .55f * (1 - .5f * hz)));
        c = mix(c, b, on); c = mix(c, mix(dk, fog, .4f * hz + .05f), spire); if (spire > 0 || on > 0) { float d = len((f - .5f) * w, v - top + .055f); if (h2(k, i + 11) > .62f) c = add(c, mul(c3(1.6f, .15f, .12f), expf(-d * d / 2.5e-6f) * 1.6f + expf(-d * 200) * .3f)); }
        c = add(c, mul(c3(.10f, .30f, .34f), expf(-(HG - v) * 13) * .11f));
    }
    return c;
}
static C city(float u, float v) {
    if (v < HG) return city_up(u, v); float d = v - HG, w = (noise(u * 30, d * 260) - .5f) + (noise(u * 9 + 4, d * 90) - .5f); C a = { 0, 0, 0 };
    // Smeared downwards, as lights on a wet street are.
    for (int i = 0; i < 5; i++) a = add(a, city_up(u + w * (.004f + d * .05f), fmaxf(0, HG - d * (.62f + .27f * i) - w * .012f))); a = mul(a, .2f * (.62f - .9f * d)); return add(a, c3(.004f, .010f, .014f));
}
static C valley(float u, float v) {
    float X = u - U * .5f + .333f, sx = .400f, sy = .345f, d = len(X - sx, (v - sy) * 1.02f); static const C s[4] = { { .20f, .125f, .085f }, { .52f, .30f, .125f }, { 1.05f, .62f, .24f }, { 1.45f, .92f, .42f } }; static const float p[4] = { 0, .20f, .37f, .52f };
    C c = ramp(v, 4, s, p); c = mul(c, .55f + .65f * expf(-d * 1.8f)); c = add(c, mul(c3(1.6f, .88f, .34f), expf(-d * 6) * .8f)); float n = fbm(X * 3 + fbm(X * 3, v * 9, 3) + 2, v * 13 + 5, 6); c = mix(c, add(c3(.36f, .20f, .12f), mul(c3(1.6f, .88f, .36f), expf(-d * 4) * n)), ss(.52f, .74f, n) * .72f * ss(.45f, .3f, v)); c = mix(c, c3(4.6f, 3.4f, 1.8f), ss(.0285f, .0265f, d));
    for (int i = 0; i < 6; i++) {
        float k = i / 5.f, B = .515f + .062f * i, w = (X - .385f - .02f * i), h = B - (.030f + .22f * k) * powf(fabsf(w) * 2.1f, 1.25f) * (w < 0 ? 1.05f : .85f) - (.110f - .050f * k) * (rid(X * (3.1f + .8f * i) + i * 3.7f, i * 2.2f + 1, 6) - .35f);
        float in = ss(h - .0008f, h + .0010f, v); if (in <= 0) continue; float dep = v - h; C haze = mix(c3(1.25f, .74f, .31f), c3(.82f, .43f, .19f), cl(fabsf(X - sx) * 2)), rock = c3(.020f, .014f, .011f); float mist = expf(-fmaxf(0, B + .02f - v) * 24) * (1 - k) * .75f;
        float tex = (fbm(X * 24 + dep * 25, v * 26 - X * 14 + i, 4) - .5f) * .30f * (1 - k * .5f); C q = mix(haze, rock, cl(.14f + .86f * powf(k, .75f) - mist + tex * (.4f + k))); q = add(q, mul(c3(1.3f, .70f, .25f), ss(.006f, 0, dep) * expf(-fabsf(X - sx) * 3.2f) * .55f)); c = mix(c, q, in);
        if (i > 2 && i < 5) { float tr = 0; for (int j = -2; j <= 2; j++) { float cell = .0105f + .004f * (i - 3), x = (floorf(X / cell) + j + .5f + (h2((int)floorf(X / cell) + j, i) - .5f) * .8f) * cell; if (h2((int)floorf(X / cell) + j, i + 50) < .30f) continue; tr = fmaxf(tr, 0); (void)x; } }
    }
    // Shafts of light down into the valley.
    float a = atan2f(X - sx, v - sy), ray = powf(fbm(a * 9 + 3, 1.5f, 3), 2) * expf(-d * 2.3f) * ss(.05f, .22f, v - sy); c = add(c, mul(c3(1.1f, .62f, .24f), ray * .75f));
    // Someone on the last ridge, looking out.
    float gx = X - .515f, gy = v - .7060f, nr = .745f + .055f * (.62f - X) - .012f * fbm(X * 24, 5, 4) - .055f * ss(.36f, .56f, X) * ss(.76f, .57f, X); float gnd = ss(nr - .0008f, nr + .0008f, v); C blk = c3(.011f, .0075f, .006f); c = mix(c, blk, gnd);
    float grass = ss(.0f, .010f * noise(X * 420, 3), v - nr + .010f * noise(X * 420, 3)) ; c = mix(c, blk, grass * .9f); (void)gx; (void)gy;
    float fx = .487f, fy = .745f + .055f * (.62f - fx) - .012f * fbm(fx * 24, 5, 4) - .055f * ss(.36f, .56f, fx) * ss(.76f, .57f, fx) + .002f, H = .062f, q = (fy - v) / H, m = 0, dx = (X - fx) / H;
    if (q > -.05f && q < 1.05f) { m = fmaxf(m, ss(.012f, -.012f, len(dx, q - .925f) - .068f)); m = fmaxf(m, ss(.012f, -.012f, fabsf(dx) - (.105f + .045f * ss(.80f, .42f, q))) * ss(.40f, .43f, q) * ss(.85f, .80f, q)); m = fmaxf(m, ss(.012f, -.012f, fabsf(fabsf(dx) - .062f - .01f * (.4f - q)) - .042f) * ss(.45f, .42f, q)); m = fmaxf(m, ss(.012f, -.012f, seg(dx, q, .13f, .78f, .20f, .47f) - .030f)); m = fmaxf(m, ss(.012f, -.012f, seg(dx, q, -.13f, .78f, -.27f, .55f) - .030f)); m = fmaxf(m, ss(.010f, -.010f, seg(dx, q, -.27f, .92f, -.29f, .0f) - .011f)); m = fmaxf(m, ss(.012f, -.012f, fmaxf(fabsf(dx - .0f) - .13f, fabsf(q - .64f) - .13f) )); }
    c = mix(c, blk, m); return c;
}
#define HT .520f
static C tide_up(float u, float v) {
    float X = u - U * .5f + .333f; static const C s[4] = { { .055f, .115f, .200f }, { .15f, .27f, .39f }, { .42f, .54f, .62f }, { .86f, .80f, .74f } }; static const float p[4] = { 0, .20f, .40f, .53f }; C c = ramp(v, 4, s, p);
    c = add(c, mul(c3(.75f, .42f, .26f), expf(-len((X - .52f) * .8f, (v - .50f) * 2.2f) * 4.2f) * .55f)); float n = fbm(X * 2.4f + 7, v * 11 + 3, 6); c = mix(c, c3(.30f, .40f, .50f), ss(.50f, .78f, n) * .50f * ss(.48f, .3f, v)); c = add(c, mul(c3(.5f, .34f, .26f), ss(.56f, .70f, n) * ss(.70f, .56f, n - .06f) * ss(.12f, .45f, v) * .28f));
    for (int i = 0; i < 2; i++) { float h = HT - .003f - (i ? .070f : .060f) * ss(i ? .26f : .66f, i ? .0f : .30f, X + .05f * i) * (.4f + rid(X * (5 + 3 * i) + i * 9 + 2, 3, 5)) * (i ? 1.05f : .8f), in = ss(h - .001f, h + .001f, v); C k = i ? c3(.13f, .19f, .25f) : c3(.38f, .47f, .53f); k = mix(k, c3(.72f, .70f, .67f), expf(-(HT - v) * 55) * .6f); c = mix(c, k, in * (h < HT - .005f)); }
    return c;
}
static float rower(float x, float y) { // about 1 wide, standing on y = 0, upwards
    float m = 0; float t = x / .5f; if (fabsf(x) < .5f && y < .16f) { float up = .085f + .060f * t * t, lo = -.055f * (1 - powf(fabsf(t), 3.2f)); m = fmaxf(m, ss(-.004f, .004f, y - lo) * ss(.004f, -.004f, y - up)); }
    m = fmaxf(m, ss(.004f, -.004f, len((x + .02f) / .85f, y - .235f) - .0f - .052f * 1.f + .0f)); m = fmaxf(m, ss(.005f, -.005f, seg(x, y, -.030f, .205f, .012f, .090f) - .050f)); m = fmaxf(m, ss(.005f, -.005f, len(x + .046f, y - .300f) - .034f)); m = fmaxf(m, ss(.004f, -.004f, seg(x, y, -.03f, .215f, .125f, .165f) - .016f)); m = fmaxf(m, ss(.0035f, -.0035f, seg(x, y, .04f, .190f, .62f, -.030f) - .0075f)); m = fmaxf(m, ss(.0035f, -.0035f, seg(x, y, .04f, .175f, -.56f, -.020f) - .0065f) * .9f); return m;
}
static C tide(float u, float v) {
    float X = u - U * .5f + .333f, d = v - HT; C c;
    if (d < 0) c = tide_up(u, v); else { float z = 1.f / (d + .02f), w = (noise(u * z * .5f + 2, z * 1.9f) - .5f) * .35f + (noise(u * z * 1.5f, z * 5.f) - .5f) * .25f + (noise(u * 26, d * 210) - .5f) * .18f * ss(.02f, .3f, d); c = mul(tide_up(u + w * d * .05f, fmaxf(0, HT - d * 1.05f - w * d * .5f)), .80f - .55f * d); c = add(c, mul(c3(.5f, .33f, .22f), ss(.12f, .22f, w) * .10f)); }
    float fog = expf(-fabsf(d) * 26) * (.45f + .5f * fbm(X * 5, v * 24, 4)); c = mix(c, c3(.80f, .77f, .73f), fog * .62f);
    float S = .200f, bx = (X - .300f) / S, by = (.655f - v) / S, m = rower(bx, by); C bk = c3(.020f, .032f, .046f); c = mix(c, bk, m);
    float rw = (noise(u * 40, v * 330) - .5f) * .05f * cl((v - .655f) * 18); m = rower(bx + rw, -by - .075f + rw * .6f); c = mix(c, bk, m * .62f * (v > .664f));
    // Rings where the oars were.
    for (int i = 0; i < 2; i++) { float r = len((X - (i ? .185f : .428f)), (v - .6625f) * 4.6f); for (int k = 1; k < 5; k++) c = add(c, mul(c3(.5f, .5f, .5f), expf(-powf((r - .012f * k * (i ? 1 : 1.2f)) / .0016f, 2)) * .14f / k)); }
    return c;
}
#define HS .690f
static C lost_up(float u, float v) {
    float X = u - U * .5f + .333f; static const C s[4] = { { .016f, .006f, .008f }, { .070f, .014f, .016f }, { .34f, .050f, .040f }, { .95f, .22f, .10f } }; static const float p[4] = { 0, .28f, .54f, .70f }; C c = ramp(v, 4, s, p);
    float a = fbm(X * 2.2f + 3, v * 4.5f + 1, 4), n = fbm(X * 3.2f + a * 2.2f, v * 7.5f + a * 1.7f, 7), m = fbm(X * 3.2f + a * 2.2f + .02f, v * 7.5f + a * 1.7f - .20f, 6), up = ss(.69f, .1f, v), lit = cl(.42f + (n - m) * 4.6f); c = mix(c, mix(c3(.020f, .007f, .010f), mix(c3(.17f, .028f, .026f), c3(.95f, .19f, .085f), ss(.30f, .66f, v)), lit), ss(.36f, .62f, n) * (.90f - .15f * (1 - up)));
    float h = HS - .010f - .040f * ss(.5f, .0f, X) * fbm(X * 6, 2, 5); c = mix(c, c3(.040f, .010f, .013f), ss(h - .001f, h + .001f, v)); return c;
}
static C lost_(float u, float v) {
    float X = u - U * .5f + .333f; C c; if (v < HS) c = lost_up(u, v); else { float d = v - HS, z = 1.f / (d + .02f), w = (noise(u * z * .9f, z * 2.6f) - .5f) + (noise(u * z * 2.3f, z * 6.7f) - .5f) * .8f + (noise(u * 34, d * 240) - .5f) * .7f; c = mul(lost_up(u + w * d * .2f, fmaxf(0, HS - d - w * d * .7f)), .55f - .5f * d); float cr = ss(.72f, .92f, .6f * noise(u * z * .9f, z * 2.6f) + .55f * noise(u * z * 2.3f, z * 6.7f)); c = add(c, mul(c3(.75f, .22f, .15f), cr * .30f)); }
    // The headland and its lighthouse.
    float g = .742f - .115f * ss(.30f, .47f, X) - .030f * ss(.47f, .60f, X) - .016f * fbm(X * 22, 7, 5) - .010f * rid(X * 40, 2, 3), in = ss(g - .0010f, g + .0012f, v); C rk = add(c3(.011f, .0055f, .0075f), mul(c3(.24f, .045f, .030f), ss(.50f, .86f, fbm(X * 60, v * 90, 5)) * ss(.07f, 0, v - g) * .30f)); c = mix(c, rk, in);
    float lx = .500f, foot = .640f, top = .345f, f = (v - top) / (foot - top), dx = X - lx, w = .0125f + .0095f * f; C tw = mul(mix(c3(.30f, .060f, .045f), c3(.018f, .008f, .011f), ss(-.8f, .55f, dx / w)), 1.f); if (f > 0 && f < 1.02f) { float st = f * 4.2f; int bnd = ((int)floorf(st)) & 1; C t2 = bnd ? tw : mul(tw, .42f); c = mix(c, t2, ss(w + .0006f, w - .0006f, fabsf(dx))); }
    float ty = v - top; float gal = ss(.0195f, .0185f, fabsf(dx)) * ss(-.0035f, -.0030f, ty) * ss(.0025f, .0020f, ty), rail = ss(.0190f, .0182f, fabsf(dx)) * ss(.0008f, .0003f, fabsf(ty + .0135f)), rm = ss(.0100f, .0092f, fabsf(dx)) * ss(-.033f, -.0325f, ty) * ss(.001f, 0, ty), dome = ss(.0005f, -.0005f, len(dx, (ty + .032f) * .95f) - .0118f) * (ty < -.032f), pin = ss(.0008f, .0003f, fabsf(dx)) * ss(-.060f, -.059f, ty) * ss(-.04f, -.042f, ty);
    c = mix(c, c3(.012f, .006f, .009f), cl(gal + rail + dome + pin)); float dl = len(dx, ty + .017f); c = mix(c, mul(c3(2.6f, .42f, .22f), .55f), rm * .92f); c = add(c, mul(c3(1.f, .13f, .07f), expf(-dl * 22) * .50f + expf(-dl * 70) * .8f)); for (int i = -1; i <= 1; i++) c = mix(c, c3(.012f, .006f, .009f), ss(.0006f, .0002f, fabsf(dx - i * .0046f)) * rm);
    float hx = X - .553f, hy = v - .640f; float hs = ss(.0230f, .0224f, fabsf(hx)) * ss(-.017f - .010f * (1 - fabsf(hx) / .024f), -.0165f - .010f * (1 - fabsf(hx) / .024f), hy) * ss(.010f, .008f, hy); c = mix(c, c3(.010f, .006f, .008f), hs); c = mix(c, c3(1.7f, .40f, .16f), ss(.0030f, .0024f, fabsf(hx + .008f)) * ss(.0030f, .0024f, fabsf(hy + .007f)));
    return c;
}
// A picture that keeps breaking up.
static C lost(float u, float v) {
    float b = 0, k = 0; static const float B[6][3] = { { .172f, .012f, .035f }, { .300f, .0045f, -.060f }, { .418f, .020f, .020f }, { .447f, .005f, -.085f }, { .560f, .009f, .040f }, { .655f, .004f, -.05f } };
    for (int i = 0; i < 6; i++) if (fabsf(v - B[i][0]) < B[i][1]) { b = B[i][2]; k = 1; }
    if (k == 0) return lost_(u, v); C a = lost_(u + b + .006f, v), m = lost_(u + b, v), z = lost_(u + b - .006f, v); C c = c3(a.r * 1.15f, m.g, z.b * 1.6f + .01f); float sc = .82f + .18f * sinf(v * 2600); return mul(c, sc);
}
#define HV .600f
static C lights_up(float u, float v) {
    float X = u - U * .5f + .333f; static const C s[4] = { { .008f, .026f, .055f }, { .022f, .085f, .135f }, { .085f, .235f, .285f }, { .60f, .46f, .34f } }; static const float p[4] = { 0, .24f, .44f, .60f }; C c = ramp(v, 4, s, p); c = add(c, mul(stars(u, v, .017f, .3f, 131, .6f), ss(.3f, .05f, v)));
    float n = fbm(X * 2.8f + 1, v * 12 + 6, 6); c = mix(c, c3(.10f, .15f, .19f), ss(.50f, .74f, n) * .55f); c = add(c, mul(c3(.75f, .32f, .18f), ss(.55f, .72f, n) * ss(.28f, .56f, v) * .20f));
    float h0 = HV - .012f - .060f * fbm(X * 4 + 3, 8, 5); c = mix(c, c3(.085f, .16f, .19f), ss(h0 - .001f, h0 + .001f, v));
    // Two hillsides of houses.
    for (int i = 0; i < 2; i++) {
        float e = i ? ss(.30f, .80f, X) : ss(.30f, -.12f, X), h = HV - .004f - (i ? .235f : .200f) * e - .012f * fbm(X * 30, i + 2.f, 4) * (e > .01f), in = ss(h - .001f, h + .001f, v) * (e > .008f); if (in <= 0) continue; C k = mix(c3(.014f, .036f, .050f), c3(.050f, .080f, .085f), .5f * fbm(X * 30, v * 40, 3)); c = mix(c, k, in);
        float cw = .0135f, ch = .0115f; for (int b = 0; b < 2; b++) { float gy = (v + b * ch * .5f) / ch; int iy = (int)floorf(gy); float gx = X / cw + (iy & 1) * .5f; int ix = (int)floorf(gx); float r = h2(ix + i * 90 + b * 17, iy); float hy = (iy + .5f) * ch - b * ch * .5f; if (hy < h + .008f || r < .32f) continue; float px = (gx - ix - .5f) * cw, py = (gy - iy - .5f) * ch, wl = ss(.0050f, .0044f, fabsf(px)) * ss(-.0030f - .0026f * (1 - fabsf(px) / .005f), -.0026f - .0026f * (1 - fabsf(px) / .005f), py) * ss(.0046f, .0040f, py);
            C wall = mul(mix(c3(.15f, .17f, .16f), c3(.24f, .17f, .12f), h2(ix, iy + 9)), .30f + .3f * h2(ix + 3, iy)); if (py < -.0026f) wall = mul(wall, .35f); c = mix(c, wall, wl * in); float wn = 0; for (int q = -1; q <= 1; q += 2) if (h2(ix * 2 + q, iy * 3 + b) > .38f) wn += ss(.0011f, .0006f, fabsf(px - q * .0021f)) * ss(.0012f, .0007f, fabsf(py - .0006f)); c = mix(c, mul(c3(4.2f, 2.1f, .70f), .5f + .6f * h2(ix, iy * 5)), cl(wn) * in); c = add(c, mul(c3(1.f, .46f, .14f), expf(-len(px, py) * 150) * .22f * (r > .5f) * in)); }
    }
    for (int i = 0; i < 9; i++) { float x = -.02f + i * .088f, d = len(X - x, v - HV + .012f); c = add(c, mul(c3(1.f, .52f, .18f), expf(-d * 80) * .55f)); c = add(c, mul(c3(4.f, 2.6f, 1.2f), expf(-d * d / 3.2e-6f))); }
    return c;
}
static C lights(float u, float v) {
    float X = u - U * .5f + .333f; C c; if (v < HV) c = lights_up(u, v); else { float d = v - HV, w = (noise(u * 36, d * 240) - .5f) + (noise(u * 11 + 2, d * 80) - .5f) * .8f; C a = { 0, 0, 0 }; for (int i = 0; i < 4; i++) a = add(a, lights_up(u + w * (.004f + d * .06f), fmaxf(0, HV - d * (.70f + .22f * i) - w * .014f))); c = mul(a, .25f * (.70f - .7f * d)); c = add(c, c3(.004f, .012f, .018f)); }
    // Fishing boats.
    for (int i = 0; i < 2; i++) { float S = i ? .070f : .048f, bx = X - (i ? .455f : .215f), by = v - (i ? .690f : .648f), k = hull(bx, by, S, S * .24f); k = fmaxf(k, ss(.0009f, 0, fmaxf(fabsf(bx + S * .30f) - S * .26f, fabsf(by + S * .26f) - S * .24f))); k = fmaxf(k, ss(.0008f, 0, fabsf(bx - S * .12f) - .0009f) * ss(-S * 1.5f, -S * 1.48f, by) * ss(.001f, 0, by)); k = fmaxf(k, ss(.0008f, 0, seg(bx, by, S * .12f, -S * 1.45f, S * .95f, -S * .12f) - .0003f) * .7f); c = mix(c, c3(.008f, .017f, .024f), cl(k)); c = mix(c, c3(3.6f, 2.0f, .75f), ss(S * .15f, S * .13f, fabsf(bx + S * .30f)) * ss(S * .09f, S * .07f, fabsf(by + S * .31f))); C g = lamp(X, v, (i ? .455f : .215f) + S * .12f, (i ? .690f : .648f) - S * 1.5f, .35f); c = add(c, g); c = add(c, mul(c3(1, .5f, .16f), expf(-len(bx + S * .30f, by + S * .3f) * 40) * .28f)); }
    // Lights out of focus, close to the lens.
    for (int i = 0; i < 9; i++) { float x = h2(i, 61) * .74f - .04f, y = .80f + .20f * h2(i * 3, 62), r = .022f + .030f * h2(i, 63), d = len(X - x, v - y), e = ss(r + .002f, r - .003f, d); c = add(c, mul(i % 3 == 1 ? c3(.30f, .75f, .85f) : c3(1.1f, .52f, .18f), e * (.085f + .06f * ss(r * .55f, r, d)))); }
    return c;
}
static C scene(int id, float u, float v) { switch (id) { case 1: return signal(u, v); case 2: return harbour(u, v); case 3: return orbit(u, v); case 4: return lanterns(u, v); case 5: return north(u, v); case 6: return city(u, v); case 7: return valley(u, v); case 8: return tide(u, v); case 9: return lost(u, v); default: return lights(u, v); } }
static inline float tone(float x) { x *= .92f; float y = (x * (2.51f * x + .03f)) / (x * (2.43f * x + .59f) + .14f); return powf(cl(y), 1 / 2.2f); }
static int W, H, ID; static uint8_t *out;
static void *work(void *a) {
    int k = (int)(intptr_t)a; static const float ox[4] = { .125f, .375f, .625f, .875f }, oy[4] = { .625f, .125f, .875f, .375f };
    for (int y = k; y < H; y += 2) for (int x = 0; x < W; x++) {
        C c = { 0, 0, 0 }; for (int s = 0; s < 4; s++) { C q = scene(ID, (x + ox[s]) / H, (y + oy[s]) / H); q.r = fminf(q.r, 6); q.g = fminf(q.g, 6); q.b = fminf(q.b, 6); c = add(c, q); } c = mul(c, .25f);
        float u = (x + .5f) / H, v = (y + .5f) / H, vx = (u - U * .5f) / (U * .5f), vy = (v - .5f) * 2, vig = 1 - .34f * powf(vx * vx * .5f + vy * vy * .5f, 1.6f); c = mul(c, vig); float g = (h2(x, y + 5) - .5f) * .020f, q[3] = { tone(c.r), tone(c.g), tone(c.b) }; for (int i = 0; i < 3; i++) out[(y * W + x) * 3 + i] = (uint8_t)(cl(q[i] + g) * 255 + .5f);
    }
    return NULL;
}
int main(int n, char **a) { ID = atoi(a[1]); W = atoi(a[2]); H = atoi(a[3]); U = (float)W / H; out = malloc(W * H * 3); pthread_t t[2]; for (int i = 0; i < 2; i++) pthread_create(t + i, 0, work, (void *)(intptr_t)i); for (int i = 0; i < 2; i++) pthread_join(t[i], 0); FILE *f = fopen(a[4], "wb"); fwrite(out, W * H, 3, f); fclose(f); }
