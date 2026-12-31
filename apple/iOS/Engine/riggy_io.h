#ifndef RIGGY_IO_H
#define RIGGY_IO_H
#include <stdint.h>
#if __has_include(<Libavformat/avformat.h>)
#include <Libavformat/avformat.h>
#include <Libavcodec/avcodec.h>
#else
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#endif

/// RiggyIPTV's stream reader: FFmpeg reads films, catch-up and MPEG-TS channels through it.
///
/// IPTV accounts usually allow one connection at a time, so this reader
///  - never has two connections open: the old one is closed before the next is opened,
///  - waits and tries again when the provider says the account is still busy (401, 403, 429…),
///    also in the middle of a film (a skip, or a dropped connection), not only when it opens,
///  - connects only when bytes are really needed, and keeps what it has read in memory, so jumping
///    around a file while opening or skipping needs far fewer connections,
///  - always starts from the original address (redirect tokens are often single-use).
typedef struct RiggyIO RiggyIO;

typedef struct {
    const char *url, *user_agent, *referrer;
    int live;               ///< 1 = endless stream: no seeking, reopened by itself when it drops
    int busy_seconds;       ///< how long to keep trying while the account is busy (0 = 20)
    int cache_mb;           ///< memory for films (0 = 48)
} RiggyIOOptions;

/// Returns 1 to stop at once.
typedef int (*RiggyStop)(void *opaque);

RiggyIO *riggy_io_create(const RiggyIOOptions *o, RiggyStop stop, void *opaque);
/// Connects and reads the first bytes. 0, or an FFmpeg error code.
int riggy_io_open(RiggyIO *r);
/// 1 if the address turned out to be an HLS playlist rather than a video.
int riggy_io_is_playlist(RiggyIO *r);
/// The context to give to an AVFormatContext (pb, with AVFMT_FLAG_CUSTOM_IO). Owned by `r`.
AVIOContext *riggy_io_context(RiggyIO *r);
/// Closes the connection and frees everything.
void riggy_io_free(RiggyIO **r);

int64_t riggy_io_size(RiggyIO *r);          ///< -1 if unknown
int riggy_io_seekable(RiggyIO *r);
/// Ends the connection now; everything else is freed later (from the reading thread, when it has finished).
void riggy_io_hang_up(RiggyIO *r);
int riggy_io_can_cut(RiggyIO *r);           ///< the connection can be ended at once
int riggy_io_connections(RiggyIO *r);       ///< how many times it has connected
int riggy_io_reopened(RiggyIO *r);          ///< how many times a live stream was reopened
int riggy_io_waiting(RiggyIO *r);           ///< 1 while waiting for a busy provider
int riggy_io_last_error(RiggyIO *r);        ///< last FFmpeg error code from the network, 0 = none
int riggy_io_http_status(int averror);      ///< 401, 403, 404… or 0
/// Reads an HLS list as a whole: its text, or NULL and why in `error` (AVERROR_INVALIDDATA: what's there is no list). `from` is where it
/// came from in the end, `cookies` what its server wants to see again; either may be NULL. All three are freed with av_free.
char *riggy_list(const RiggyIOOptions *o, RiggyStop stop, void *opaque, char **from, char **cookies, int *error);
/// The pieces of HLS, and its lists again and again, FFmpeg fetches by itself, and it forgets most of what it was told for the first of
/// them. With this they're all asked for in the same way. Attached before avformat_open_input, and freed after the context.
typedef struct RiggyPieces RiggyPieces;
RiggyPieces *riggy_pieces_attach(AVFormatContext *s, const char *user_agent, const char *referrer, const char *cookies);
void riggy_pieces_free(RiggyPieces **p);
/// Writes what FFmpeg reports to a file (only the self test asks for this).
void riggy_log_to(const char *path);

/// A decoder for a text subtitle track (SRT, ASS, MP4 text, WebVTT), or NULL for other kinds.
AVCodecContext *riggy_text_open(const AVStream *st);
/// The words in one subtitle packet, plain text with line breaks (free with av_free), or NULL.
char *riggy_text_decode(AVCodecContext *c, AVPacket *pkt);
#endif
