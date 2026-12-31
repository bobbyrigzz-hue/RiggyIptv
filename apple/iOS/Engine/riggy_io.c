#include "riggy_io.h"
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#if __has_include(<Libavutil/time.h>)
#include <Libavutil/time.h>
#include <Libavutil/mem.h>
#include <Libavutil/dict.h>
#include <Libavutil/opt.h>
#include <Libavutil/log.h>
#include <Libavutil/error.h>
#include <Libavutil/macros.h>
#else
#include <libavutil/time.h>
#include <libavutil/mem.h>
#include <libavutil/dict.h>
#include <libavutil/opt.h>
#include <libavutil/log.h>
#include <libavutil/error.h>
#include <libavutil/macros.h>
#endif

#define BLOCK (256 * 1024)
#define PIPE (64 * 1024)
/// A jump forward shorter than this reads on instead of opening a new connection.
#define READ_ON (4 * 1024 * 1024)

typedef struct { int64_t index; int len; uint64_t used; uint8_t *data; } Block;

struct RiggyIO {
    char *url, *ua, *ref;
    int live, busy_seconds;
    RiggyStop stop; void *opaque;
    AVIOContext *out;       // what FFmpeg reads from
    AVIOContext *net;       // the one connection
    int64_t pos;            // where FFmpeg is
    int64_t net_pos;        // where the connection is
    int64_t size;
    int ranges;             // the server answers "from byte N"
    int64_t hanging;        // while hanging up: when to stop, whatever happens
    int64_t last_read;
    Block *blocks; int nblocks; uint64_t clock;
    uint8_t head[16]; int head_len, head_pos;   // a live stream's first bytes, looked at before playing
    atomic_int connections, reopened, waiting, last_error;
};

static int stopped(RiggyIO *r) { return r->stop && r->stop(r->opaque); }
static int interrupt_cb(void *p) {
    RiggyIO *r = p;
    return r->hanging ? av_gettime_relative() > r->hanging : stopped(r);
}

static int nap(RiggyIO *r, double seconds) {
    int64_t until = av_gettime_relative() + (int64_t)(seconds * 1e6);
    while (av_gettime_relative() < until) {
        if (stopped(r)) return AVERROR_EXIT;
        av_usleep(20000);
    }
    return stopped(r) ? AVERROR_EXIT : 0;
}

// FFmpeg has these two but leaves them out of its public headers: together they give a connection's socket.
struct URLContext;
extern struct URLContext *ffio_geturlcontext(AVIOContext *s);
extern int ffurl_get_file_handle(struct URLContext *h);

static int socket_of(AVIOContext *c) {
    struct URLContext *u = c ? ffio_geturlcontext(c) : NULL;
    int fd = u ? ffurl_get_file_handle(u) : -1, type = 0; socklen_t n = sizeof type;
    return fd > 2 && !getsockopt(fd, SOL_SOCKET, SO_TYPE, &type, &n) && type == SOCK_STREAM ? fd : -1;
}

/// Closes the connection so that the provider notices straight away.
///
/// When we've been reading slower than the provider sends, its side is paused by TCP, and on Apple's
/// systems a plain close isn't noticed there until its next probe, 5 to 60 seconds later. Until then
/// the account counts as in use and everything else is refused. So the socket is told to cut the line
/// (a TCP reset) instead. If that can't be done, take in what has already arrived: that wakes
/// the sender, and its next packet usually meets a closed door.
static void hang_up(RiggyIO *r) {
    if (!r->net) return;
    int cut = 0, fd = socket_of(r->net);
    if (fd > 0) {
        struct linger now = { 1, 0 };
        cut = !setsockopt(fd, SOL_SOCKET, SO_LINGER, &now, sizeof now);
    }
    if (!cut && (!r->live || av_gettime_relative() - r->last_read > 250000)) {
        uint8_t *bin = av_malloc(PIPE);
        int64_t t = av_gettime_relative();
        r->hanging = t + 150000;
        for (int64_t total = 0; bin && total < 16 << 20;) {
            int got = avio_read_partial(r->net, bin, PIPE);
            int64_t now = av_gettime_relative();
            // Nothing was waiting any more: we've caught up with the sender.
            if (got <= 0 || now - t > 15000 || now > r->hanging) break;
            total += got; t = now;
        }
        av_free(bin);
    }
    int64_t from = av_gettime_relative();
    r->hanging = from + 150000;
    avio_closep(&r->net);
    r->hanging = 0;
    av_log(NULL, AV_LOG_VERBOSE, "riggy_io %p: %s in %.1f ms\n", r, cut ? "cut" : "closed", (av_gettime_relative() - from) / 1e3);
}

static int dial_once(RiggyIO *r, int64_t offset) {
    hang_up(r);
    AVDictionary *o = NULL;
    AVIOInterruptCB cb = { interrupt_cb, r };
    if (r->ua && *r->ua) av_dict_set(&o, "user_agent", r->ua, 0);
    if (r->ref && *r->ref) av_dict_set(&o, "referer", r->ref, 0);
    av_dict_set(&o, "icy", "0", 0);
    av_dict_set(&o, "multiple_requests", "0", 0);
    // FFmpeg can't read the phone's list of trusted certificates, so with checking on every https stream
    // would be refused. (Signing in to the provider goes through iOS, which does check.)
    av_dict_set(&o, "tls_verify", "0", 0);
    av_dict_set(&o, "rw_timeout", r->live ? "12000000" : "20000000", 0);
    // Live streams get a plain request; files ask for "from byte N", which also shows whether skipping works.
    av_dict_set(&o, "seekable", r->live ? "0" : "-1", 0);
    if (offset > 0) av_dict_set_int(&o, "offset", offset, 0);
    atomic_fetch_add(&r->connections, 1);
    int e = avio_open2(&r->net, r->url, AVIO_FLAG_READ, &cb, &o);
    av_dict_free(&o);
    if (e < 0) { r->net = NULL; return e; }
    r->net_pos = offset;
    r->last_read = av_gettime_relative();
    if (!r->live) {
        int64_t s = avio_size(r->net);
        if (s > 0) r->size = s;
        if (r->net->seekable & AVIO_SEEKABLE_NORMAL) r->ranges = 1;
    }
    return 0;
}

int riggy_io_http_status(int e) {
    if (e == AVERROR_HTTP_BAD_REQUEST) return 400;
    if (e == AVERROR_HTTP_UNAUTHORIZED) return 401;
    if (e == AVERROR_HTTP_FORBIDDEN) return 403;
    if (e == AVERROR_HTTP_NOT_FOUND) return 404;
    if (e == AVERROR_HTTP_OTHER_4XX) return 429;
    if (e == AVERROR_HTTP_SERVER_ERROR) return 500;
#ifdef AVERROR_HTTP_TOO_MANY_REQUESTS
    if (e == AVERROR_HTTP_TOO_MANY_REQUESTS) return 429;
#endif
    return 0;
}

/// Connects at `offset`, waiting patiently while the account is busy.
static int dial(RiggyIO *r, int64_t offset) {
    static const double steps[] = { 0.4, 0.6, 0.8, 1, 1.5, 2, 2, 3 };
    int64_t began = av_gettime_relative();
    int e = 0, faults = 0;
    for (int i = 0;; i++) {
        if (stopped(r)) return AVERROR_EXIT;
        e = dial_once(r, offset);
        av_log(NULL, AV_LOG_VERBOSE, "riggy_io %p: from %lld: %s\n", r, (long long)offset, e < 0 ? av_err2str(e) : "open");
        if (e >= 0) { atomic_store(&r->waiting, 0); atomic_store(&r->last_error, 0); return 0; }
        if (stopped(r)) return AVERROR_EXIT;
        atomic_store(&r->last_error, e);
        int code = riggy_io_http_status(e);
        // Asked for "from byte N", FFmpeg reports a 401 as a broken connection: it misses the place in the answer
        // before it looks at the number. So that means busy here as well.
        int busy = code == 401 || code == 403 || code == 429 || (offset > 0 && e == AVERROR(EIO));
        if (code == 404 || code == 400) break;
        // Anything else (server error, no answer): a few tries only.
        if (!busy && ++faults >= 4) break;
        double spent = (av_gettime_relative() - began) / 1e6;
        if (spent > r->busy_seconds) break;
        atomic_store(&r->waiting, 1);
        if (nap(r, steps[i < 7 ? i : 7]) < 0) return AVERROR_EXIT;
    }
    atomic_store(&r->waiting, 0);
    return e;
}

// MARK: memory of what's been read (files only)

static Block *find_block(RiggyIO *r, int64_t index) {
    for (int i = 0; i < r->nblocks; i++)
        if (r->blocks[i].data && r->blocks[i].index == index) return &r->blocks[i];
    return NULL;
}

static Block *new_block(RiggyIO *r, int64_t index) {
    Block *b = NULL;
    for (int i = 0; i < r->nblocks; i++) {
        Block *c = &r->blocks[i];
        if (!c->data) { b = c; break; }
        // The start of the file (its header) stays.
        if (c->index < 8) continue;
        if (!b || c->used < b->used) b = c;
    }
    if (!b) b = &r->blocks[r->nblocks - 1];
    if (!b->data && !(b->data = av_malloc(BLOCK))) return NULL;
    b->index = index; b->len = 0; b->used = ++r->clock;
    return b;
}

/// Remembers bytes that arrived in order from the connection.
static void remember(RiggyIO *r, int64_t at, const uint8_t *p, int n) {
    while (n > 0) {
        int64_t index = at / BLOCK; int in = (int)(at % BLOCK);
        int take = FFMIN(n, BLOCK - in);
        Block *b = find_block(r, index);
        if (!b && in == 0) b = new_block(r, index);
        // Only blocks filled from their start without gaps are kept.
        if (b && in <= b->len) { if (in + take > b->len) { memcpy(b->data + in, p, take); b->len = in + take; } b->used = ++r->clock; }
        at += take; p += take; n -= take;
    }
}

static int recall(RiggyIO *r, int64_t at, uint8_t *dst, int n) {
    Block *b = find_block(r, at / BLOCK);
    int in = (int)(at % BLOCK);
    if (!b || in >= b->len) return 0;
    n = FFMIN(n, b->len - in);
    memcpy(dst, b->data + in, n);
    b->used = ++r->clock;
    return n;
}

// MARK: what FFmpeg calls

static int read_live(RiggyIO *r, uint8_t *dst, int n) {
    if (r->head_pos < r->head_len) {
        n = FFMIN(n, r->head_len - r->head_pos);
        memcpy(dst, r->head + r->head_pos, n); r->head_pos += n;
        return n;
    }
    int64_t silent = av_gettime_relative();
    for (;;) {
        if (stopped(r)) return AVERROR_EXIT;
        if (r->net) {
            int got = avio_read_partial(r->net, dst, n);
            if (got > 0) { r->last_read = av_gettime_relative(); return got; }
            if (stopped(r)) return AVERROR_EXIT;
            hang_up(r);
        }
        // The channel dropped: open it again and carry on. FFmpeg finds its place in the stream by itself.
        if (av_gettime_relative() - silent > 25 * 1000000LL) return AVERROR(EIO);
        atomic_store(&r->waiting, 1);
        if (nap(r, 0.3) < 0) return AVERROR_EXIT;
        int e = dial(r, 0);
        if (e < 0) return e;
        atomic_fetch_add(&r->reopened, 1);
    }
}

static int read_file(RiggyIO *r, uint8_t *dst, int n) {
    if (r->size > 0 && r->pos >= r->size) return AVERROR_EOF;
    int got = recall(r, r->pos, dst, n);
    if (got > 0) { r->pos += got; return got; }
    uint8_t *skip = NULL;
    int tries = 0, result;
    for (;;) {
        if (stopped(r)) { result = AVERROR_EXIT; break; }
        // Move the connection to where we need to read: read on if it's just ahead, else reconnect there.
        if (!r->net || r->pos < r->net_pos || r->pos - r->net_pos > READ_ON) {
            // Start at a block boundary, so the block can be remembered whole.
            int64_t at = r->ranges ? r->pos / BLOCK * BLOCK : 0;
            if (!r->ranges && r->net_pos > 0 && r->pos > READ_ON) { result = AVERROR(ENOSYS); break; }
            int e = dial(r, at);
            if (e < 0 && at != r->pos && r->ranges) e = dial(r, r->pos);
            if (e < 0) { result = e; break; }
        }
        if (r->net_pos < r->pos) {
            if (!skip && !(skip = av_malloc(PIPE))) { result = AVERROR(ENOMEM); break; }
            int want = (int)FFMIN(PIPE, r->pos - r->net_pos);
            got = avio_read_partial(r->net, skip, want);
            if (got > 0) { remember(r, r->net_pos, skip, got); r->net_pos += got; continue; }
        } else {
            got = avio_read_partial(r->net, dst, n);
            if (got > 0) { remember(r, r->net_pos, dst, got); r->net_pos += got; r->pos += got; result = got; break; }
        }
        if (stopped(r)) { result = AVERROR_EXIT; break; }
        // Nothing more came. The real end, or did the connection drop part-way?
        av_log(NULL, AV_LOG_WARNING, "riggy_io %p: nothing at %lld (wanted %lld of %lld): %s\n", r, (long long)r->net_pos, (long long)r->pos, (long long)r->size, got < 0 ? av_err2str(got) : "end");
        hang_up(r);
        if (r->size <= 0) {
            if (got < 0 && got != AVERROR_EOF) atomic_store(&r->last_error, got);
            result = got == 0 ? AVERROR_EOF : got; break;
        }
        if (!r->ranges || ++tries > 6) { atomic_store(&r->last_error, got ? got : AVERROR(EIO)); result = AVERROR(EIO); break; }
        if (nap(r, 0.3 * tries) < 0) { result = AVERROR_EXIT; break; }
    }
    av_free(skip);
    return result;
}

static int on_read(void *p, uint8_t *dst, int n) {
    RiggyIO *r = p;
    return r->live ? read_live(r, dst, n) : read_file(r, dst, n);
}

static int64_t on_seek(void *p, int64_t offset, int whence) {
    RiggyIO *r = p;
    whence &= ~AVSEEK_FORCE;
    if (whence == AVSEEK_SIZE) return r->size > 0 ? r->size : AVERROR(ENOSYS);
    if (r->live) return AVERROR(ENOSYS);
    if (whence == SEEK_CUR) offset += r->pos;
    else if (whence == SEEK_END) { if (r->size <= 0) return AVERROR(ENOSYS); offset += r->size; }
    if (offset < 0) return AVERROR(EINVAL);
    // Only note the place: the connection moves when bytes from there are really read.
    r->pos = offset;
    return offset;
}

// MARK: open and close

RiggyIO *riggy_io_create(const RiggyIOOptions *o, RiggyStop stop, void *opaque) {
    RiggyIO *r = av_mallocz(sizeof *r);
    if (!r) return NULL;
    r->url = av_strdup(o->url); r->ua = av_strdup(o->user_agent ? o->user_agent : "");
    // FFmpeg only knows addresses that start in small letters.
    if (r->url && strstr(r->url, "://")) for (char *p = r->url; *p != ':'; p++) if (*p >= 'A' && *p <= 'Z') *p += 32;
    r->ref = av_strdup(o->referrer ? o->referrer : "");
    r->live = o->live; r->busy_seconds = o->busy_seconds > 0 ? o->busy_seconds : 20;
    r->stop = stop; r->opaque = opaque; r->size = -1;
    if (!r->live) {
        r->nblocks = (o->cache_mb > 0 ? o->cache_mb : 48) * 4;
        r->blocks = av_calloc(r->nblocks, sizeof *r->blocks);
    }
    uint8_t *buf = av_malloc(PIPE);
    if (buf) r->out = avio_alloc_context(buf, PIPE, 0, r, on_read, NULL, on_seek);
    if (!r->url || !r->out || (!r->live && !r->blocks)) { if (!r->out) av_free(buf); riggy_io_free(&r); return NULL; }
    return r;
}

int riggy_io_open(RiggyIO *r) {
    int e = dial(r, 0);
    if (e < 0) return e;
    int s = !r->live && r->ranges && r->size > 0;
    r->out->seekable = s ? AVIO_SEEKABLE_NORMAL : 0;
    return 0;
}

int riggy_io_is_playlist(RiggyIO *r) {
    uint8_t b[16] = { 0 }; int n = 0;
    while (n < 10) {
        int got = r->live ? (r->net ? avio_read_partial(r->net, b + n, 10 - n) : 0) : read_file(r, b + n, 10 - n);
        if (got <= 0) break;
        n += got;
    }
    if (r->live) { memcpy(r->head, b, n); r->head_len = n; r->head_pos = 0; } else r->pos = 0;
    const uint8_t *p = b;
    if (n >= 3 && p[0] == 0xEF && p[1] == 0xBB && p[2] == 0xBF) p += 3;
    return !memcmp(p, "#EXTM3U", 7);
}

AVIOContext *riggy_io_context(RiggyIO *r) { return r->out; }

void riggy_io_free(RiggyIO **pr) {
    RiggyIO *r = pr ? *pr : NULL;
    if (!r) return;
    *pr = NULL;
    hang_up(r);
    if (r->out) { av_freep(&r->out->buffer); avio_context_free(&r->out); }
    for (int i = 0; r->blocks && i < r->nblocks; i++) av_free(r->blocks[i].data);
    av_free(r->blocks); av_free(r->url); av_free(r->ua); av_free(r->ref);
    av_free(r);
}

int64_t riggy_io_size(RiggyIO *r) { return r->size; }
int riggy_io_seekable(RiggyIO *r) { return r->out && r->out->seekable; }
void riggy_io_hang_up(RiggyIO *r) { hang_up(r); }
int riggy_io_can_cut(RiggyIO *r) { return socket_of(r->net) > 0; }
int riggy_io_connections(RiggyIO *r) { return atomic_load(&r->connections); }
int riggy_io_reopened(RiggyIO *r) { return atomic_load(&r->reopened); }
int riggy_io_waiting(RiggyIO *r) { return atomic_load(&r->waiting); }
int riggy_io_last_error(RiggyIO *r) { return atomic_load(&r->last_error); }

// MARK: HLS

/// What every request is told. FFmpeg can't read the phone's list of trusted certificates, see `dial_once`.
static void manners(AVDictionary **o, const char *ua, const char *ref, const char *cookies) {
    if (ua && *ua) av_dict_set(o, "user_agent", ua, 0);
    if (ref && *ref) av_dict_set(o, "referer", ref, 0);
    if (cookies && *cookies) av_dict_set(o, "cookies", cookies, AV_DICT_DONT_OVERWRITE);
    av_dict_set(o, "icy", "0", 0);
    av_dict_set(o, "tls_verify", "0", 0);
    av_dict_set(o, "rw_timeout", "15000000", AV_DICT_DONT_OVERWRITE);
}

char *riggy_list(const RiggyIOOptions *o, RiggyStop stop, void *opaque, char **from, char **cookies, int *error) {
    RiggyIO r = { .stop = stop, .opaque = opaque };
    AVIOInterruptCB cb = { interrupt_cb, &r };
    AVDictionary *d = NULL; AVIOContext *c = NULL;
    manners(&d, o->user_agent, o->referrer, NULL);
    int e = avio_open2(&c, o->url, AVIO_FLAG_READ, &cb, &d);
    av_dict_free(&d);
    if (e < 0) { *error = e; return NULL; }
    int n = 0, room = 64 << 10, looked = 0; char *t = av_malloc(room + 1);
    while (t && !stopped(&r)) {
        if (n == room) {
            // The list of a very long film has some thousands of lines.
            if (room >= 8 << 20) break;
            char *more = av_realloc(t, (room *= 2) + 1); if (!more) { av_freep(&t); break; }
            t = more;
        }
        int got = avio_read_partial(c, (uint8_t *)t + n, room - n);
        if (got <= 0) break;
        n += got;
        if (!looked && n >= 10) {
            const char *p = t; looked = 1;
            if (!memcmp(p, "\xEF\xBB\xBF", 3)) p += 3;
            if (memcmp(p, "#EXTM3U", 7)) break;
            looked = 2;
        }
    }
    if (t && looked == 2 && !stopped(&r)) {
        t[n] = 0;
        av_opt_get(c, "location", AV_OPT_SEARCH_CHILDREN, (uint8_t **)from);
        av_opt_get(c, "cookies", AV_OPT_SEARCH_CHILDREN, (uint8_t **)cookies);
    } else { av_freep(&t); *error = stopped(&r) ? AVERROR_EXIT : AVERROR_INVALIDDATA; }
    avio_closep(&c);
    return t;
}

struct RiggyPieces { char *ua, *ref, *cookies; int (*usual)(struct AVFormatContext *, AVIOContext **, const char *, int, AVDictionary **); };

static int piece_open(struct AVFormatContext *s, AVIOContext **pb, const char *url, int flags, AVDictionary **options) {
    RiggyPieces *p = s->opaque; AVDictionary *own = NULL, **o = options ? options : &own;
    manners(o, p->ua, p->ref, p->cookies);
    int e = p->usual(s, pb, url, flags, o);
    av_dict_free(&own);
    return e;
}

RiggyPieces *riggy_pieces_attach(AVFormatContext *s, const char *user_agent, const char *referrer, const char *cookies) {
    RiggyPieces *p = av_mallocz(sizeof *p);
    if (!p) return NULL;
    p->ua = av_strdup(user_agent ? user_agent : ""); p->ref = av_strdup(referrer ? referrer : ""); p->cookies = av_strdup(cookies ? cookies : "");
    p->usual = s->io_open; s->io_open = piece_open; s->opaque = p;
    return p;
}

void riggy_pieces_free(RiggyPieces **pp) {
    RiggyPieces *p = pp ? *pp : NULL;
    if (!p) return;
    *pp = NULL;
    av_free(p->ua); av_free(p->ref); av_free(p->cookies); av_free(p);
}

// MARK: what FFmpeg says (for the self test)

static FILE *diary;
static void write_diary(void *from, int level, const char *f, va_list v) {
    if (level > AV_LOG_VERBOSE || !diary) return;
    char line[600]; int start = 1;
    av_log_format_line(from, level, f, v, line, sizeof line, &start);
    // One line at a time, whichever thread it comes from.
    fprintf(diary, "%.2f %s", av_gettime_relative() / 1e6, line); fflush(diary);
}
void riggy_log_to(const char *path) {
    if (!(diary = fopen(path, "w"))) return;
    av_log_set_level(AV_LOG_VERBOSE); av_log_set_callback(write_diary);
}

// MARK: text subtitles

AVCodecContext *riggy_text_open(const AVStream *st) {
    const AVCodecDescriptor *d = avcodec_descriptor_get(st->codecpar->codec_id);
    if (!d || !(d->props & AV_CODEC_PROP_TEXT_SUB)) return NULL;
    const AVCodec *codec = avcodec_find_decoder(st->codecpar->codec_id);
    AVCodecContext *c = codec ? avcodec_alloc_context3(codec) : NULL;
    if (!c) return NULL;
    if (avcodec_parameters_to_context(c, st->codecpar) < 0) { avcodec_free_context(&c); return NULL; }
    c->pkt_timebase = st->time_base;
    if (avcodec_open2(c, codec, NULL) < 0) { avcodec_free_context(&c); return NULL; }
    return c;
}

char *riggy_text_decode(AVCodecContext *c, AVPacket *pkt) {
    AVSubtitle sub; int got = 0;
    memset(&sub, 0, sizeof sub);
    if (avcodec_decode_subtitle2(c, &sub, &got, pkt) < 0 || !got) return NULL;
    size_t cap = 1;
    for (unsigned i = 0; i < sub.num_rects; i++) {
        const char *s = sub.rects[i]->ass ? sub.rects[i]->ass : sub.rects[i]->text;
        if (s) cap += strlen(s) + 1;
    }
    char *out = av_mallocz(cap); size_t n = 0;
    for (unsigned i = 0; out && i < sub.num_rects; i++) {
        const char *s = sub.rects[i]->ass;
        // An ASS line is eight comma-separated fields, then the words.
        if (s) { for (int f = 0; f < 8 && s; f++) { s = strchr(s, ','); if (s) s++; } }
        else s = sub.rects[i]->text;
        if (!s) continue;
        if (n && out[n - 1] != '\n') out[n++] = '\n';
        int brace = 0;
        for (; *s; s++) {
            if (*s == '{') { brace = 1; continue; }
            if (*s == '}' && brace) { brace = 0; continue; }
            if (brace || *s == '\r') continue;
            if (*s == '\\' && (s[1] == 'N' || s[1] == 'n')) { out[n++] = '\n'; s++; continue; }
            if (*s == '\\' && s[1] == 'h') { out[n++] = ' '; s++; continue; }
            out[n++] = *s;
        }
        while (n && (out[n - 1] == '\n' || out[n - 1] == ' ')) out[--n] = 0;
    }
    avsubtitle_free(&sub);
    if (out && !n) av_freep(&out);
    return out;
}
