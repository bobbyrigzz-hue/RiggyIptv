// Checks riggy_io against mock_provider.py: cc test_io.c ../../iOS/Engine/riggy_io.c -lavformat -lavcodec -lavutil
#include "../../Engine/riggy_io.h"
#include <libavutil/time.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <pthread.h>
static int fails; static volatile int stop_now;
static int stop(void *o) { return stop_now; }
#define CHECK(c, ...) do { int ok_ = (c); printf("%s ", ok_ ? "ok  " : "FAIL"); printf(__VA_ARGS__); puts(""); if (!ok_) fails++; } while (0)
static double now(void) { return av_gettime_relative() / 1e6; }
typedef struct { RiggyIO *io; AVFormatContext *f; int v; int64_t last; } S;
static int open_s(S *s, const char *url, int live) {
    RiggyIOOptions o = { url, "test", "", live, 0, 0 };
    s->io = riggy_io_create(&o, stop, NULL); s->last = AV_NOPTS_VALUE;
    int e = riggy_io_open(s->io); if (e < 0) { riggy_io_free(&s->io); return e; }
    CHECK(riggy_io_can_cut(s->io), "the connection can be cut");
    CHECK(!riggy_io_is_playlist(s->io), "a video isn't a playlist");
    s->f = avformat_alloc_context(); s->f->pb = riggy_io_context(s->io); s->f->flags |= AVFMT_FLAG_CUSTOM_IO; s->f->probesize = 1000000;
    e = avformat_open_input(&s->f, url, NULL, NULL); if (e < 0) return e;
    avformat_find_stream_info(s->f, NULL);
    s->v = av_find_best_stream(s->f, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0); return 0;
}
static void close_s(S *s) { if (s->f) avformat_close_input(&s->f); riggy_io_free(&s->io); }
// Reads until a video packet; its time in seconds, or -1.
static double vid(S *s) {
    AVPacket *p = av_packet_alloc(); double t = -1;
    while (av_read_frame(s->f, p) >= 0) { int v = p->stream_index == s->v; if (v) t = p->pts * av_q2d(s->f->streams[s->v]->time_base); av_packet_unref(p); if (v) break; }
    av_packet_free(&p); return t;
}
static double seek(S *s, double t) { if (av_seek_frame(s->f, -1, (int64_t)(t * 1e6), AVSEEK_FLAG_BACKWARD) < 0) return -2; return vid(s); }
static void film(const char *base, const char *ext) {
    char u[256]; snprintf(u, 256, "%s/movie/u/p/100.%s", base, ext); S s = {0}; double t0 = now();
    CHECK(open_s(&s, u, 0) == 0, "%s opens (%.1fs, %d connections)", ext, now() - t0, s.io ? riggy_io_connections(s.io) : 0);
    if (!s.f) return;
    CHECK(s.f->duration > 890 * 1000000LL, "%s knows its length", ext);
    double jumps[] = { 300, 330, 320, 600, 610, 30, 890, 10 };
    for (int i = 0; i < 8; i++) { t0 = now(); double g = seek(&s, jumps[i]); CHECK(g >= 0 && g <= jumps[i] + .1 && g > jumps[i] - 3, "%s skip to %.0f landed %.2f (%.1fs, %d connections)", ext, jumps[i], g, now() - t0, riggy_io_connections(s.io)); }
    double a = -1; for (int i = 0; i < 2000; i++) a = vid(&s); CHECK(a > 80, "%s plays on to %.1f", ext, a);
    close_s(&s);
}
static void *stopper(void *a) { av_usleep(400000); stop_now = 1; return NULL; }
int main(int c, char **v) {
    const char *b = v[1]; char u[256]; avformat_network_init(); av_log_set_level(getenv("LOUD") ? AV_LOG_VERBOSE : AV_LOG_ERROR);
    if (c > 2) { // live that drops: must carry on
        S s = {0}; snprintf(u, 256, "%s/live/u/p/1.ts", b); CHECK(open_s(&s, u, 1) == 0, "live opens"); double t0 = now(); int n = 0;
        while (now() - t0 < 12) { if (vid(&s) < 0) break; n++; }
        CHECK(now() - t0 >= 12 && n > 200, "live survives drops (%d pictures, reopened %d times)", n, riggy_io_reopened(s.io)); close_s(&s); return fails; }
    if (getenv("ONLY")) { film(b, getenv("ONLY")); printf("%d failed\n", fails); return fails; }
    for (int i = 1; i <= 6; i++) { S s = {0}; double t0 = now(); snprintf(u, 256, "%s/live/u/p/%d.ts", b, i); int e = open_s(&s, u, 1); double t = e ? -1 : vid(&s); CHECK(t >= 0, "channel %d plays after %.1fs", i, now() - t0); close_s(&s); }
    film(b, "mp4"); film(b, "mkv");
    { S s = {0}; snprintf(u, 256, "%s/timeshift/u/p/60/2026-01-01:10-03/1.ts", b); CHECK(open_s(&s, u, 0) == 0 && vid(&s) >= 0, "catch-up opens"); CHECK(!riggy_io_seekable(s.io), "catch-up has no byte ranges"); close_s(&s); }
    { S s = {0}; snprintf(u, 256, "%s/movie/u/p/100.mkv", b); open_s(&s, u, 0); int si = av_find_best_stream(s.f, AVMEDIA_TYPE_SUBTITLE, -1, -1, NULL, 0); AVCodecContext *d = riggy_text_open(s.f->streams[si]); char *w = NULL;
      AVPacket *p = av_packet_alloc(); for (int i = 0; i < 3000 && !w && av_read_frame(s.f, p) >= 0; i++) { if (p->stream_index == si) w = riggy_text_decode(d, p); av_packet_unref(p); }
      CHECK(w && !strcmp(w, "Hello from the subtitles"), "subtitle text: %s", w ? w : "-"); av_free(w); av_packet_free(&p); avcodec_free_context(&d); close_s(&s); }
    { S s = {0}; snprintf(u, 256, "%s/live/u/p/1.ts", b); open_s(&s, u, 1); S t = {0}; snprintf(u, 256, "%s/live/u/p/2.ts", b);
      pthread_t th; stop_now = 0; pthread_create(&th, NULL, stopper, NULL); double t0 = now(); int e = open_s(&t, u, 1); CHECK(e == AVERROR_EXIT && now() - t0 < .7, "stopping while busy is instant (%.2fs)", now() - t0); pthread_join(th, NULL); stop_now = 0; close_s(&s); }
    printf("%d failed\n", fails); return fails;
}
