// A stretch of coast at sunset, 1280x720, for the pictures of the app: what a nature channel would show.
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define W 1280
#define H 720
#define T 2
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
#define HZ .585f
#define SX 1.18f
#define SY .372f
static float t_;
// How high each range of hills is above the water, at a place along the coast.
static float ridge(int i, float x) {
    static const float base[4] = { .050f, .040f, .022f, -.010f }, amp[4] = { .190f, .165f, .135f, .150f }, fr[4] = { 1.25f, 1.7f, 2.3f, 2.1f }, sp[4] = { .006f, .011f, .019f, .034f };
    x += t_ * sp[i]; float n = fbm(x * fr[i] + i * 41.7f, i * 7.3f, 6), k = 1 - fabsf(2 * fbm(x * fr[i] * 1.7f + i * 13.1f, 3.3f + i, 5) - 1);
    float side = i == 3 ? ss(.95f, 0.f, x - t_ * sp[i]) + .5f * ss(1.45f, 1.9f, x - t_ * sp[i]) : i == 2 ? .55f + .6f * ss(.9f, 1.8f, x - t_ * sp[i]) : 1;
    return base[i] + amp[i] * side * (.55f * n + .45f * k * k) - (i == 3 ? .02f : 0);
}
static C sky(float u, float v, int full) {
    float e = cl((HZ - v) / HZ), dx = u - SX, dy = (v - SY) * 1.05f, d = sqrtf(dx * dx + dy * dy);
    C top = c3(.022f, .026f, .085f), mid = c3(.17f, .070f, .185f), low = c3(.78f, .235f, .150f), hor = c3(1.25f, .52f, .17f);
    C c = e < .16f ? mix(hor, low, ss(0, .16f, e)) : e < .5f ? mix(low, mid, ss(.14f, .52f, e)) : mix(mid, top, ss(.45f, 1.f, e));
    c = mul(c, .62f + .55f * expf(-dx * dx * 1.1f));
    c = add(c, mul(c3(1.5f, .62f, .20f), .75f * expf(-d * 5.2f)));
    c = add(c, mul(c3(1.8f, .95f, .42f), .9f * expf(-d * 16.f)));
    if (full) {
        // Long clouds, lit from below by the sun.
        float cx = u * .95f + t_ * .0065f, cy = powf(e, .75f) * 4.6f;
        float w = fbm(cx * 1.4f + 3.1f, cy * .8f + 11.f, 3), n = fbm(cx * 1.9f + w * 1.1f, cy * 1.75f + w * .8f, 6), m = fbm(cx * 1.9f + w * 1.1f + .02f, cy * 1.75f + w * .8f - .16f, 5);
        float cov = ss(.47f, .72f, n) * ss(.02f, .14f, e) * (1 - .35f * ss(.75f, 1.f, e));
        float lit = cl(.5f + (n - m) * 4.2f), near = expf(-d * 1.55f);
        C bright = mix(c3(.60f, .17f, .21f), c3(1.75f, .72f, .30f), cl(near * 1.5f)), dark = mix(c3(.085f, .050f, .125f), c3(.36f, .125f, .145f), cl(near * 1.7f));
        c = mix(c, mix(dark, bright, lit), cov * .86f);
    }
    float disc = ss(.0375f, .0345f, d); c = mix(c, c3(4.2f, 2.7f, 1.35f), disc);
    return c;
}
static C land(float u, float v, int full) {
    C c = sky(u, v, full); float up = HZ - v;
    static const float depth[4] = { .22f, .46f, .73f, .965f };
    for (int i = 0; i < 4; i++) {
        float h = ridge(i, u); if (up > h + .0016f) continue;
        float in = ss(h + .0016f, h - .0010f, up);
        C haze = mul(mix(c3(.95f, .36f, .20f), c3(.42f, .15f, .23f), cl(fabsf(u - SX) * .95f)), .72f), rock = c3(.020f, .013f, .034f);
        float d = depth[i], mist = expf(-fmaxf(up, 0) * (26 - i * 4)) * (1 - d) * 1.25f;
        // The slopes, very faintly.
        float tex = i < 3 ? (fbm(u * 26 + i * 9, v * 34, 3) - .5f) * .16f * (1 - d * .6f) : 0;
        C k = mix(haze, rock, cl(d - mist + tex));
        // Light along the ridge, on the side of the sun.
        float rim = ss(.007f, 0, h - up) * expf(-fabsf(u - SX) * 1.7f) * (i < 3 ? .5f : .28f);
        k = add(k, mul(c3(1.f, .42f, .17f), rim));
        c = mix(c, k, in);
    }
    return c;
}
static float pine(float u, float v, float x, float foot, float tall) {
    float f = (v - (foot - tall)) / tall; if (f < 0 || f > 1.02f) return 0;
    float sway = sinf(t_ * .9f + x * 9) * .0014f * (1 - f), dx = fabsf(u - x - sway);
    float saw = f * 11 + noise(x * 90, f * 14) * .9f; saw -= floorf(saw);
    float half = tall * .17f * powf(f, .85f) * (.42f + .58f * saw) + .0011f;
    if (f > .93f) half = tall * .018f;
    return ss(half + .0012f, half - .0012f, dx);
}
static C scene(float u, float v) {
    C c;
    if (v < HZ) c = land(u, v, 1);
    else {
        float d = v - HZ, z = 1.f / (d + .012f);
        float w1 = noise(u * z * .55f + t_ * .22f, z * 1.5f + t_ * .55f), w2 = noise(u * z * 1.9f - t_ * .35f, z * 3.9f + t_ * 1.0f), w3 = noise(u * 7.f + t_ * .10f, d * 90.f - t_ * .55f);
        float w4 = noise(u * 17.f + t_ * .16f, d * 210.f - t_ * 1.1f), near = cl(d * 2.4f);
        float w = (w1 - .5f) * (.9f - .5f * near) + (w2 - .5f) * .65f + (w3 - .5f) * (.5f + .55f * near) + (w4 - .5f) * .5f * near;
        float rv = HZ - d * (1.02f + .12f * w) - w * d * .34f, ru = u + w * d * .16f;
        C r = land(ru, fmaxf(rv, .0f), 1);
        float f = .30f + .62f * powf(1 - cl(d * 2.0f), 2.2f);
        c = add(mul(r, f), mul(c3(.012f, .012f, .034f), 1));
        // The sun's path on the water.
        float dx = (u - SX) / (.030f + d * .36f), path = expf(-dx * dx);
        float g = ss(.53f, .80f, (.5f - .22f * near) * w1 + (.5f - .12f * near) * w2 + .34f * near * w4 + .06f * path);
        c = add(c, mul(c3(2.7f, 1.25f, .50f), path * g * (1.05f - .9f * cl(d * 1.8f))));
        c = add(c, mul(c3(1.3f, .55f, .22f), path * .16f));
        // Mist where the water meets the hills.
        c = mix(c, c3(.95f, .40f, .22f), .42f * expf(-d * 60) * expf(-fabsf(u - SX) * .9f));
    }
    // The near shore: a dark bank with pines, left and right.
    float pan = t_ * .012f, x = u + pan;
    float bank = .985f - .20f * ss(.62f, -.05f, u) - .075f * ss(1.38f, 1.80f, u) - .030f * fbm(x * 3.1f, 5.f, 5) - .006f * fbm(x * 60.f, 1.f, 2);
    float k = ss(bank - .002f, bank + .002f, v);
    static const float px[13] = { .035f, .085f, .15f, .20f, .265f, .335f, .43f, .53f, 1.52f, 1.60f, 1.675f, 1.73f, 1.80f }, ph[13] = { .47f, .60f, .40f, .52f, .33f, .25f, .165f, .10f, .13f, .21f, .29f, .24f, .36f };
    for (int i = 0; i < 13 && k < 1; i++) {
        float X = px[i] + .058f - pan, foot = .985f - .20f * ss(.62f, -.05f, X) - .075f * ss(1.38f, 1.80f, X) + .015f, p = pine(u, v, X, foot, ph[i]);
        if (p > k) k = p;
    }
    c = mix(c, c3(.0060f, .0045f, .0115f), k);
    return c;
}
static float bird(float u, float v) {
    float a = 0;
    for (int i = 0; i < 6; i++) {
        static const float bx[6] = { 0, .045f, .082f, -.040f, .118f, -.066f }, by[6] = { 0, .017f, .040f, .030f, .031f, .062f };
        float X = 1.02f - t_ * .017f + bx[i], Y = .235f + by[i] - t_ * .0016f + .003f * sinf(t_ * .7f + i), s = .0135f * (1 - .06f * i), dx = (u - X) / s, dy = (v - Y) / s;
        if (fabsf(dx) > 1.2f || fabsf(dy) > 1.4f) continue;
        float fl = sinf(t_ * (6.4f + .35f * i) + i * 1.9f), ax = fabsf(dx), wing = -(fl * .62f) * ax + .38f * (ax * ax) * (.5f + fl * .5f);
        a = fmaxf(a, ss(.20f * (1.05f - ax * .7f), .05f, fabsf(dy - wing)) * ss(1.06f, .98f, ax));
    }
    return a;
}
static inline float tone(float x) { x *= .86f; float y = (x * (2.51f * x + .03f)) / (x * (2.43f * x + .59f) + .14f); return powf(cl(y), 1 / 2.2f); }
static uint8_t *out; static int frame;
static void *work(void *a) {
    int k = (int)(intptr_t)a;
    for (int y = k; y < H; y += T) for (int x = 0; x < W; x++) {
        C c = { 0, 0, 0 };
        for (int s = 0; s < 2; s++) { float u = (x + (s ? .75f : .25f)) / H, v = (y + (s ? .25f : .75f)) / H; c = add(c, scene(u, v)); }
        c = mul(c, .5f); float u = (x + .5f) / H, v = (y + .5f) / H;
        c = mix(c, c3(.03f, .015f, .03f), bird(u, v) * .92f);
        float vx = (u - .889f) / .889f, vy = (v - .5f) / .5f, vig = 1 - .30f * powf(vx * vx * .6f + vy * vy * .5f, 1.4f);
        float g = (h2(x + frame * 131, y + frame * 977) - .5f) * .013f; c = mul(c, vig);
        uint8_t *p = out + (y * W + x) * 3; float q[3] = { tone(c.r), tone(c.g), tone(c.b) };
        for (int i = 0; i < 3; i++) p[i] = (uint8_t)(cl(q[i] + g) * 255 + .5f);
    }
    return NULL;
}
int main(int n, char **a) {
    int from = atoi(a[1]), to = atoi(a[2]), by = n > 3 ? atoi(a[3]) : 1; out = malloc(W * H * 3);
    for (frame = from; frame < to; frame += by) {
        t_ = frame / 25.f; pthread_t th[T];
        for (int i = 0; i < T; i++) pthread_create(th + i, 0, work, (void *)(intptr_t)i);
        for (int i = 0; i < T; i++) pthread_join(th[i], 0);
        fwrite(out, W * H, 3, stdout);
    }
}
