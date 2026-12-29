// Two functions that a shared FFmpeg keeps to itself; our reader uses them to cut a connection at once.
// How the beginning of these structures looks is the same from FFmpeg 4 to 9 (libavformat/url.h).
#include <libavformat/avio.h>
struct URLProtocol;
typedef struct URLContext { const AVClass *av_class; const struct URLProtocol *prot; } URLContext;
struct URLProtocol { const char *name; void *before_it[10]; int (*url_get_file_handle)(URLContext *); };
URLContext *ffio_geturlcontext(AVIOContext *s) { URLContext *h = s ? s->opaque : 0; return h && h->prot ? h : 0; }
int ffurl_get_file_handle(URLContext *h) { return h && h->prot && h->prot->url_get_file_handle ? h->prot->url_get_file_handle(h) : -1; }
