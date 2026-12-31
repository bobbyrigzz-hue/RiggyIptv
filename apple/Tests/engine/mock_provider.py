#!/usr/bin/env python3
"""A pretend Xtream provider with the awkward habits of real ones, for testing the player.

  - ONE connection per account: a second one is answered 401, and the slot stays taken for LINGER
    seconds after a connection closes;
  - every stream address answers with a redirect to a single-use token address;
  - films support byte ranges, and optionally drop the connection part-way;
  - live channels are endless MPEG-TS sent at playing speed after a short burst;
  - catch-up is plain MPEG-TS without a length (no ranges), starting at the minute asked for.

Usage: mock_provider.py PORT MEDIA_DIR      (MEDIA_DIR has live.ts, movie.mp4, movie.mkv, catchup.ts, epg table made here)
"vip" adds packages made of channels and films that have a category of their own too, and tells it as panels do: 1 with a
list of categories, 2 with a line for each, 3 only when asked for the package, 4 not at all (everything gets the whole list).
"down=1": the provider answers nothing but errors. "dated=1": films say when they were made, without which iOS's own downloader can't go on with one.
"hold=5": every ten seconds a channel stands still for five, and what was missed then comes at once.
"parts=8&uneven=2": a channel comes in parts of eight seconds, each up to two seconds later than it should, as 4K often does.
"line=0.8": no more comes through than eight tenths of what the channel needs. "lose=0.002": so many of its packets never come.
"shift=1767000000": a channel's film, which is a minute long and goes round and round, begins at that moment instead of with every minute.
"rate=3e6&first=0.2&full=2e7": the first fifth of what's asked for of a film comes with twenty million bytes a second (without `full` as
fast as it goes), the rest with three.
"whole=1": a film only comes as a whole, "size=5": it's another file since then. "busy=1": somebody else has every
connection. "refuse=page": one connection too many gets a page with
a few words, "refuse=clip" or "refuse=clips": a film of a few seconds that says so, as a whole or in parts, "refuse=oldest": the oldest
is cut for it.
/live/…/1.m3u8 is the same channel as HLS: a list of its last pieces, which are fetched one by one. /hls/live/master.m3u8 is it in three
qualities, /hls/catchup/film.m3u8 a whole film, /hls/catchup/live the channel without a telling name, and /hls/live/none.m3u8 has the wrong one.
"hlsrate=3e5": no more than so many bytes a second for each piece, except of the smallest quality. "hlsrefuse=2": the next two lists are refused.
"?ext=jpg": what the pieces are called. "?key=1": they're locked, and the list says where the key is. /files/… are files of MEDIA_DIR/files. "strangers": pieces and lists that weren't asked for in the app's name, or without the server's cookie.
GET /_stats  -> {"connections":…, "refused":…, "films": bytes sent of films, …}     GET /_set?linger=1.5&drop=0
"""
import base64, datetime, json, os, random, re, secrets, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

port, media = int(sys.argv[1]), sys.argv[2]
cfg = {"linger": 1.0, "drop": 0, "livedrop": 0, "limit": 1, "big": 0, "dated": 0, "vip": 0, "down": 0, "hold": 0, "parts": 0, "uneven": 0, "line": 0, "lose": 0, "spoil": 0, "recount": 0, "shift": 0, "rate": 0, "first": 0, "full": 0, "whole": 0, "size": 0, "busy": 0, "more": 0, "hlsrate": 0, "hlsrefuse": 0, "refuse": ""}
lock = threading.Lock()
active, released, tokens = [], [], {}
stats = {"connections": 0, "refused": 0, "most": 0, "films": 0, "log": [], "hls": {}, "strangers": 0}
TS = 188
CATCHUP_SECS = 600   # length of catchup.ts

def take(who):
    with lock:
        released[:] = [t for t in released if time.time() - t < cfg["linger"]]
        if cfg["busy"] or cfg["limit"] and len(active) + len(released) >= cfg["limit"]:
            if cfg["refuse"] == "oldest" and active:
                try: active.pop(0).connection.shutdown(2)
                except OSError: pass
            else: stats["refused"] += 1; return False
        active.append(who); stats["connections"] += 1; stats["most"] = max(stats["most"], len(active)); return True

def give(who):
    with lock:
        if who in active: active.remove(who); released.append(time.time())

def spoilt(out, r, share):
    """Damaged before it came to the provider: nothing is missing, but in some of the packets there's something else."""
    out = bytearray(out)
    for i in range(0, len(out) - TS + 1, TS):
        if r.random() < share: out[i + 60:i + 100] = r.randbytes(40)
    return bytes(out)

PIECES, MAKING, BEGAN = {}, threading.Lock(), time.time()
def pieces(name, secs):
    """A film in MPEG-TS in pieces of so many seconds that each begin with a key picture: [(from, to, seconds)], and what they all have to begin with."""
    with MAKING:
        if (name, secs) in PIECES: return PIECES[name, secs]
        d = open(os.path.join(media, name + ".ts"), "rb").read(); pmt = video = None; tables = [b"", b""]; keys = []
        for i in range(0, len(d) - TS + 1, TS):
            pid = (d[i + 1] & 31) << 8 | d[i + 2]
            if not d[i + 1] & 64: continue
            a = i + 4 + (1 + d[i + 4] if d[i + 3] & 32 else 0); t = a + 1 + d[a] if a < i + TS else a
            if pid == 0 and not tables[0]: tables[0] = d[i:i + TS]; pmt = (d[t + 10] & 31) << 8 | d[t + 11]
            elif pid == pmt and not tables[1]:
                tables[1] = d[i:i + TS]; end = t - 1 + ((d[t + 1] & 15) << 8 | d[t + 2]); k = t + 12 + ((d[t + 10] & 15) << 8 | d[t + 11])
                while k < end:
                    if d[k] in (2, 0x1b, 0x24) and video is None: video = (d[k + 1] & 31) << 8 | d[k + 2]
                    k += 5 + ((d[k + 3] & 15) << 8 | d[k + 4])
            elif pid == video and d[i + 3] & 32 and d[i + 4] and d[i + 5] & 64:
                p = d[a + 9:a + 14]; keys.append((i, ((p[0] >> 1 & 7) << 30 | p[1] << 22 | p[2] >> 1 << 15 | p[3] << 7 | p[4] >> 1) / 90000))
        last = keys[-1][1] + keys[1][1] - keys[0][1]; out = []
        for i, t in keys:
            if not out or t - out[-1][1] > secs - 0.1: out.append((i, t))
        PIECES[name, secs] = [(a, b, u - t) for (a, t), (b, u) in zip(out, out[1:] + [(len(d), last)])], b"".join(tables), d
        return PIECES[name, secs]

def recounted(out, by):
    """Put together from pieces: at every key picture all the counters go on from somewhere else, though nothing is missing."""
    out = bytearray(out)
    for i in range(0, len(out) - TS + 1, TS):
        if out[i + 1] & 95 == 65 and out[i + 2] == 0 and out[i + 3] & 32 and out[i + 4] and out[i + 5] & 64: by[0] += 5
        out[i + 3] = out[i + 3] & 0xF0 | (out[i + 3] + by[0]) & 15
    return bytes(out)

SPECIAL = {21: "hevc", 22: "hevc10", 23: "mpeg2", 24: "ac3", 25: "eac3", 26: "surround", 27: "late", 28: "lost", 29: "loop", 30: "heaac", 31: "heaac2", 32: "uhd", 33: "large", 34: "two", 35: "uhdh"}
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def js(self, o):
        b = json.dumps(o).encode()
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def raw(self, b, kind="application/json"):
        self.send_response(200); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def no(self, code):
        self.send_response(code); self.send_header("Content-Length", "0"); self.send_header("Connection", "close"); self.end_headers(); self.close_connection = True

    def do_GET(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}; p = u.path
        if p == "/_stats": return self.js(stats | {"active": len(active)})
        if p == "/_reset": stats.update(connections=0, refused=0, most=0, films=0, log=[], hls={}, strangers=0); return self.js(cfg)
        if p == "/_set":
            for k, v in q.items(): cfg[k] = v if k == "refuse" else float(v)
            return self.js(cfg)
        if p == "/player_api.php": return self.api(q)
        if p == "/xmltv.php": return self.guide()
        if p.startswith("/art/"):
            f = os.path.join(media, "art", os.path.basename(p))
            if not os.path.exists(f): return self.no(404)
            b = open(f, "rb").read()
            self.send_response(200); self.send_header("Content-Type", "image/png"); self.send_header("Content-Length", str(len(b))); self.end_headers(); return self.wfile.write(b)
        if p.startswith("/files/"):
            f = os.path.normpath(os.path.join(media, p[1:]))
            if not f.startswith(os.path.join(media, "files")) or not os.path.isfile(f): return self.no(404)
            stats["log"].append(p); stats["hls"][os.path.dirname(p)[7:]] = stats["hls"].get(os.path.dirname(p)[7:], 0) + os.path.getsize(f); return self.raw(open(f, "rb").read(), "application/octet-stream")
        if p.startswith("/hls/"): return self.hls(p.split("/", 3)[2], p.split("/", 3)[3], q)
        if p.startswith("/live/") and p.endswith(".m3u8"):
            # As panels do: on to where the list is.
            sid = int(re.search(r"/(\d+)\.\w+$", p).group(1)); stats["log"].append(p)
            self.send_response(302); self.send_header("Location", f"/hls/{SPECIAL.get(sid, 'live')}/live.m3u8?token={secrets.token_hex(8)}"); self.send_header("Content-Length", "0"); self.end_headers(); return
        if re.match(r"^/(live|movie|series|timeshift)/", p):
            t = secrets.token_hex(8); tokens[t] = self.path
            stats["log"].append(p)
            self.send_response(302); self.send_header("Location", f"{self.server.scheme}://{self.headers['Host']}/t/{t}/x"); self.send_header("Content-Length", "0"); self.send_header("Connection", "close"); self.end_headers(); self.close_connection = True; return
        if p.startswith("/t/"):
            real = tokens.pop(p.split("/")[2], None)
            if not real: return self.no(403)
            if not take(self):
                if cfg["refuse"].startswith("clip"): self.close_connection = True; return self.clip(cfg["refuse"] == "clips")
                if cfg["refuse"] != "page": return self.no(401)
                self.close_connection = True; return self.raw(b"<html>Too many connections</html>", "text/html")
            try: self.stream(urlparse(real).path)
            except (BrokenPipeError, ConnectionResetError, OSError): pass
            finally: give(self); self.close_connection = True
            return
        self.no(404)

    def hls(self, name, what, q):
        """NAME/live.m3u8: the last pieces of a channel. NAME/film.m3u8: all of a film. NAME/master.m3u8: either of them in three qualities."""
        secs = float(q.get("secs", 6)); ext = q.get("ext", "ts"); v, _, what = what.rpartition("/")
        if "RiggyIPTV" not in self.headers.get("User-Agent", "") or (what[0].isdigit() and "pass=1" not in self.headers.get("Cookie", "")): stats["strangers"] += 1
        key = bytes(range(16)).hex()
        if what == "key": b = bytes.fromhex(key); self.send_response(200); self.send_header("Content-Length", "16"); self.end_headers(); self.wfile.write(b); return
        if what == "none.m3u8": self.send_response(302); self.send_header("Location", "/live/u/p/1.ts"); self.send_header("Content-Length", "0"); self.end_headers(); return
        if cfg["hlsrefuse"] and not what[0].isdigit(): cfg["hlsrefuse"] -= 1; return self.no(401)
        def answer(text):
            b = text.encode(); self.send_response(200); self.send_header("Content-Type", "application/vnd.apple.mpegurl" if "." in what else "text/plain"); self.send_header("Set-Cookie", "pass=1; path=/")
            self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
        if what == "master.m3u8":
            return answer(("#EXTM3U\n#EXT-X-VERSION:3\n" + "".join(f'#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH={b},RESOLUTION={r},CODECS="avc1.42c01f,mp4a.40.2"\n{k}/{q.get("of", "live")}.m3u8?secs={secs}\n' for k, b, r in ((1, 900000, "640x360"), (3, 6000000, "1920x1080"), (2, 2500000, "1280x720")))))
        parts, tables, d = pieces(name, secs); n = len(parts); whole = sum(x[2] for x in parts)
        if what in ("live.m3u8", "film.m3u8", "live"):
            a = 0; b = n; out = ["#EXTM3U", "#EXT-X-VERSION:3", f"#EXT-X-TARGETDURATION:{round(max(x[2] for x in parts) + 0.49)}"]
            if what.startswith("live"):
                # A channel has been on for a while when somebody tunes in.
                now = time.time() - BEGAN + 60; b = int(now // whole) * n; t = b // n * whole
                while t + parts[b % n][2] <= now: t += parts[b % n][2]; b += 1
                a = b - int(q.get("keep", 5)); out += [f"#EXT-X-MEDIA-SEQUENCE:{a}", f"#EXT-X-DISCONTINUITY-SEQUENCE:{(a + n - 1) // n}"]
            else: out += ["#EXT-X-PLAYLIST-TYPE:VOD", "#EXT-X-MEDIA-SEQUENCE:0"]
            if "key" in q: out.append(f'#EXT-X-KEY:METHOD=AES-128,URI="/hls/{name}/key"'); ext = "locked." + ext
            for k in range(a, b):
                if k % n == 0 and k > a: out.append("#EXT-X-DISCONTINUITY")
                out += [f"#EXTINF:{parts[k % n][2]:.3f},", f"/hls/{name}/{v or 0}/{secs:g}-{k}.{ext}"]
            stats["log"].append(f"{name} {v} list {a}-{b}")
            return answer("\n".join(out + (["#EXT-X-ENDLIST"] if what == "film.m3u8" else [])) + "\n")
        m = re.match(r"([\d.]+)-(\d+)\.[\w.]+$", what)
        if not m: return self.no(404)
        parts, tables, d = pieces(name, float(m.group(1))); a, b, _ = parts[int(m.group(2)) % len(parts)]; b = tables + d[a:b]
        stats["log"].append(f"{name} {v} piece {m.group(2)}")
        if "locked" in what: b = subprocess.run(["openssl", "enc", "-aes-128-cbc", "-K", key, "-iv", f"{int(m.group(2)):032x}"], input=b, capture_output=True, check=True).stdout
        self.send_response(200); self.send_header("Content-Type", "video/mp2t" if what.endswith("ts") else "image/jpeg"); self.send_header("Content-Length", str(len(b))); self.end_headers(); t = time.time()
        for i in range(0, len(b), 32768):
            self.wfile.write(b[i:i + 32768]); stats["hls"][v] = stats["hls"].get(v, 0) + len(b[i:i + 32768])
            if cfg["hlsrate"] and v != "1": time.sleep(max(0, t + (i + 32768) / cfg["hlsrate"] - time.time()))

    def clip(self, parts):
        """A film of a few seconds that says there are too many connections, as a whole or in the parts that are asked for."""
        b = open(os.path.join(media, "live.ts"), "rb").read(5_000_000); r = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", "")) if parts else None
        a, z = (int(r.group(1)), min(len(b), int(r.group(2)) + 1) if r.group(2) else len(b)) if r else (0, len(b))
        if a >= len(b): self.send_response(416); self.send_header("Content-Range", f"bytes */{len(b)}"); self.send_header("Content-Length", "0"); self.send_header("Connection", "close"); self.end_headers(); return
        self.send_response(206 if r else 200); self.send_header("Content-Type", "video/mp2t")
        if r: self.send_header("Content-Range", f"bytes {a}-{z-1}/{len(b)}")
        self.send_header("Content-Length", str(z - a)); self.send_header("Connection", "close"); self.end_headers(); self.wfile.write(b[a:z])

    def stream(self, p):
        self.connection.settimeout(60)
        if "/live/" in p:
            sid = int(re.search(r"/(\d+)\.\w+$", p).group(1))
            if sid == 99: self.send_response(404); self.end_headers(); return
            kind = SPECIAL.get(sid)
            data = open(os.path.join(media, (kind or "live") + ".ts"), "rb").read(); secs = {None: 60, "late": 60, "lost": 16, "loop": 6, "uhd": 40, "uhdh": 40, "two": 40}.get(kind, 20)
            # For the pictures of the app: a coast at sunset instead of coloured bars.
            coast = os.path.join(media, "art", "coast.ts"); scenic = "/live/demo/" in p and not kind and os.path.exists(coast)
            if scenic: data = open(coast, "rb").read(); secs = 20
            self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.send_header("Connection", "close"); self.end_headers()
            rate = len(data) / secs; began = time.time(); sent = 0; burst = rate * (0.2 if kind == "late" else 3)
            off = 0 if scenic or kind else int((began - cfg["shift"]) % secs * rate) // TS * TS
            # In the middle of it there's always some of its sound as well.
            if kind in ("uhd", "uhdh"): off = int(5.3 * rate) // TS * TS
            r, whole, ready, line, last, by = random.Random(sid), 0, 0.0, 0.0, began, [0]
            if cfg["parts"]: burst = rate
            while True:
                if cfg["livedrop"] and time.time() - began > cfg["livedrop"]: return
                if cfg["hold"] and (time.time() - began) % 10 > 10 - cfg["hold"]: time.sleep(0.03); continue
                now = time.time(); due = (now - began) * rate + burst - sent
                if cfg["parts"]:
                    while now - began >= ready: whole += 1; ready = whole * cfg["parts"] + cfg["uneven"] * r.random()
                    due = burst + (whole - 1) * cfg["parts"] * rate - sent
                if cfg["line"]: line = min(line + (now - last) * rate * cfg["line"], rate); last = now; due = min(due, line)
                if due < TS * 50: time.sleep(0.03); continue
                n = min(int(due) // TS * TS, len(data) - off, (1 << 20) // TS * TS)
                out = data[off:off + n]
                if cfg["lose"] and sent > rate * 2: out = b"".join(out[i:i + TS] for i in range(0, n, TS) if r.random() >= cfg["lose"])
                if cfg["spoil"] and sent > rate * 2: out = spoilt(out, r, cfg["spoil"])
                if cfg["recount"]: out = recounted(out, by)
                self.wfile.write(out); sent += n; line -= n; off = (off + n) % len(data)
        if "/timeshift/" in p:
            m = re.search(r"/timeshift/[^/]+/[^/]+/(\d+)/(\d{4}-\d\d-\d\d):(\d\d)-(\d\d)/(\d+)\.(\w+)$", p)
            # (Nothing is kept from so long ago.)
            if not m or m.group(6) != "ts" or m.group(2) < "2010": self.send_response(404); self.end_headers(); return
            data = open(os.path.join(media, "catchup.ts"), "rb").read()
            minute = int(m.group(3)) * 60 + int(m.group(4))
            off = int(len(data) * ((minute % 10) * 60 / CATCHUP_SECS)) // TS * TS
            self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.send_header("Connection", "close"); self.end_headers()
            due = time.time()
            for i in range(off, len(data), 65536 // TS * TS):
                b = data[i:i + 65536 // TS * TS]; self.wfile.write(b); stats["films"] += len(b)
                if cfg["rate"]: due = max(due, time.time() - 0.1) + len(b) / cfg["rate"]; time.sleep(max(0, due - time.time()))
            return
        ext = p.rsplit(".", 1)[-1]
        f = os.path.join(media, "movie." + ext)
        # Films and episodes in several languages.
        if re.search(r"/9[05][12]\.mkv$", p): f = os.path.join(media, "words.mkv")
        if re.search(r"/930\.", p): f = os.path.join(media, "hevc." + ext)
        size = os.path.getsize(f) - int(cfg["size"]); a, z = 0, size
        r = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", "")) if not cfg["whole"] else None
        if r: a = int(r.group(1)); z = min(size, int(r.group(2)) + 1) if r.group(2) else size
        if a >= size: self.send_response(416); self.send_header("Content-Length", "0"); self.send_header("Connection", "close"); self.end_headers(); return
        self.send_response(206 if r else 200)
        self.send_header("Content-Type", "video/mp4"); self.send_header("Accept-Ranges", "bytes")
        if cfg["dated"]: self.send_header("Last-Modified", "Thu, 24 Dec 2026 10:00:00 GMT"); self.send_header("ETag", '"film"')
        if r: self.send_header("Content-Range", f"bytes {a}-{z-1}/{size}")
        self.send_header("Content-Length", str(z - a)); self.send_header("Connection", "close"); self.end_headers()
        with open(f, "rb") as fh:
            fh.seek(a); sent = 0; due = time.time()
            while sent < z - a:
                b = fh.read(min(65536, z - a - sent))
                if not b: return
                if cfg["drop"] and sent > cfg["drop"]: self.connection.close(); return
                self.wfile.write(b); sent += len(b); stats["films"] += len(b)
                rate = cfg["rate"] if sent >= (z - a) * cfg["first"] else cfg["full"]
                if rate: due = max(due, time.time() - 0.1) + len(b) / rate; time.sleep(max(0, due - time.time()))

    # ---- catalogue ----
    CH = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Screenshots/catalogue.json")))
    def rows(self, a, l, q): return self.js(with_vip(a, l, q.get("category_id")) if cfg["vip"] else l)
    def api(self, q):
        a = q.get("action", ""); base = f"http://{self.headers['Host']}"
        if cfg["down"]: return self.no(503)
        if cfg["big"] and a in BIG: return self.rows(a, json.loads(made(a, base)), q) if cfg["vip"] else self.raw(made(a, base))
        cats = []
        for c in self.CH["channels"]:
            if c[3] not in cats: cats.append(c[3])
        if not a:
            return self.js({"user_info": {"auth": 1, "status": "Active", "exp_date": str(int(time.time()) + 90 * 86400), "max_connections": str(int(cfg["limit"]) or 5), "active_cons": "0", "allowed_output_formats": ["m3u8", "ts"]}, "server_info": {"timezone": "UTC"}})
        if a == "get_live_categories": return self.rows(a, [{"category_id": str(i + 1), "category_name": c} for i, c in enumerate(cats)], q)
        if a == "get_live_streams":
            return self.rows(a, [{"num": i + 1, "stream_id": i + 1, "name": c[0], "category_id": str(cats.index(c[3]) + 1), "stream_icon": f"{base}/art/channel-{i+1}.png", "epg_channel_id": f"ch{i+1}", "tv_archive": 1 if i % 3 != 2 else 0, "tv_archive_duration": "7"} for i, c in enumerate(self.CH["channels"])]
                # One of them is there in other kinds of picture too.
                + [{"num": n, "stream_id": n, "name": "Wild Earth " + k, "category_id": str(cats.index("Documentaries") + 1), "stream_icon": f"{base}/art/channel-7.png", "epg_channel_id": "ch7", "tv_archive": 0, "tv_archive_duration": "0"} for n, k in ((13, "ᵁᴴᴰ"), (14, "HD"))], q)
        if a == "get_vod_categories": return self.rows(a, [{"category_id": "1", "category_name": "New films"}, {"category_id": "2", "category_name": "Thrillers"}], q)
        if a == "get_vod_streams": return self.rows(a, [{"stream_id": 100 + i, "name": f"{m[0]} ({m[1]})", "category_id": str(i % 2 + 1), "stream_icon": f"{base}/art/movie-{i+1}.png", "rating": str(6.4 + i * .3), "container_extension": "mkv" if i % 2 else "mp4"} for i, m in enumerate(self.CH["movies"])]
                # The first one is there in 4K too.
                + [{"stream_id": 130, "name": f"4K - {self.CH['movies'][0][0]} ({self.CH['movies'][0][1]})", "category_id": "2", "stream_icon": f"{base}/art/movie-1.png", "rating": "", "container_extension": "mkv"}], q)
        if a == "get_vod_info" and q.get("vod_id") == "101":
            return self.js({"info": {"plot": "A harbour master who hasn't slept since the ferry went down sees its lights come in, a year late.", "genre": "Mystery, Drama", "cast": "Noah Lindqvist, Ines Carvalho, Omar Haddad", "director": "Ruth Amsel", "duration_secs": 6660, "releasedate": "2024-10-04", "backdrop_path": [f"{base}/art/backdrop-2.png"]}, "movie_data": {}})
        # (The one before says nothing of how big it is.)
        if a == "get_vod_info": return self.js({"info": {"plot": "When a deep-space relay station picks up a message that shouldn't exist, its last engineer has one night to decide whether to answer.", "genre": "Sci-Fi, Thriller", "cast": "Ava Morgan, Daniel Reyes, Priya Shah", "director": "Lena Hart", "duration_secs": 7440, "bitrate": 15300 if q.get("vod_id") == "130" else 3790, "releasedate": "2025-03-14", "backdrop_path": [f"{base}/art/backdrop-1.png"]}, "movie_data": {}})
        if a == "get_series_categories": return self.rows(a, [{"category_id": "1", "category_name": "Drama"}], q)
        if a == "get_series": return self.rows(a, [{"series_id": 200 + i, "name": s[0], "category_id": "1", "cover": f"{base}/art/series-{i+1}.png", "rating": "8.1", "plot": "A coastal town, a missing ship, and a radio that only answers at night.", "last_modified": str(1766000000 - 86400 * i + int(cfg["more"]) * 86400 * (i == 0))} for i, s in enumerate(self.CH["series"])], q)
        if a == "get_series_info":
            # Every series has episodes of its own. New ones come out for the first ("/_set?more=1").
            own, more = 1000 * (int(q.get("series_id", 200)) - 200), ["Low Water", "The Long Way Home"][:int(cfg["more"])] if q.get("series_id") == "200" else []
            return self.js({"info": {"plot": "A coastal town, a missing ship, and a radio that only answers at night.", "genre": "Mystery, Drama"}, "seasons": [{"season_number": 1, "name": "Season 1"}, {"season_number": 2, "name": "Season 2"}], "episodes": {str(s): [{"id": str(200 + 100 * s + i + own), "episode_num": i + 1, "title": t, "season": s, "container_extension": "mp4", "info": {"duration_secs": 3000, "bitrate": 2300 + 90 * i, "plot": "New evidence washes ashore."}} for i, t in enumerate(names)] for s, names in ((1, ["Pilot", "The Relay", "Dead Air", "Static"]), (2, ["Undertow", "Night Tide", "Landfall"] + more))}})
        if a == "get_simple_data_table":
            i = int(q.get("stream_id", 1)); e = lambda s: base64.b64encode(s.encode()).decode(); out = []
            for s, t, title in shows(i, 5): 
                d = datetime.datetime.fromtimestamp(s, datetime.timezone.utc)
                out.append({"title": e(title), "description": e(f"A new episode of {title}."), "start": d.strftime("%Y-%m-%d %H:%M:%S"), "start_timestamp": str(s), "stop_timestamp": str(t), "has_archive": 1 if t < time.time() else 0})
            return self.js({"epg_listings": out})
        self.js([])
    def guide(self):
        if cfg["big"]: return self.raw(made("guide", ""), "application/xml")
        x = ['<?xml version="1.0"?><tv>']; f = lambda s: datetime.datetime.fromtimestamp(s, datetime.timezone.utc).strftime("%Y%m%d%H%M%S +0000")
        for i, c in enumerate(self.CH["channels"]): x.append(f'<channel id="ch{i+1}"><display-name>{c[0]}</display-name></channel>')
        for i, c in enumerate(self.CH["channels"]):
            for s, t, title in shows(i + 1, 1): x.append(f'<programme start="{f(s)}" stop="{f(t)}" channel="ch{i+1}"><title>{title}</title><desc>A new episode of {title}, only on {c[0]}.</desc></programme>')
        b = "".join(x + ["</tv>"]).encode()
        self.send_response(200); self.send_header("Content-Type", "application/xml"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)

SH = {"News": ["Morning Briefing", "World Today", "Business Hour", "The Debate", "Evening News"], "Sports": ["Matchday Live", "Goals of the Week", "Training Ground", "Race Weekend"], "Entertainment": ["The Big Quiz", "Feature Film", "Stand-Up Stage"], "Kids": ["Robo Pals", "Ocean Explorers", "Story Time"], "Documentaries": ["Planet Deep", "Wild Coasts", "Ancient Skies"], "Music": ["Retro Countdown", "Live Sessions", "80s Anthems"], "Lifestyle": ["Kitchen Masters", "Weekend Bakes", "Street Food Tour"]}
def shows(i, days):
    names = SH[H.CH["channels"][(i - 1) % 12][3]]; now = int(time.time()); t = (now - days * 86400) // 3600 * 3600; k = i; out = []
    while t < now + 4 * 86400:
        d = [1800, 3600, 2700, 3600, 5400][k % 5]; out.append((t, t + d, names[k % len(names)])); t += d; k += 1
    return out

# ---- a playlist as large and as untidy as real ones: 58,000 channels, 90,000 films, 20,000 series ("/_set?big=1")
PLACES = "UK US NL DE FR ES IT PT TR PL RO SE NO DK GR CA IE AU BE CH AT AL EX-YU LATAM AR IN PK BR".split()
KINDS = {"ENTERTAINMENT": "ONE TWO PLUS LIFE GOLD", "SPORTS": "SPORT ARENA MATCH RACING GOLF", "MOVIES": "CINEMA ACTION COMEDY DRAMA PREMIERE", "NEWS": "NEWS WORLD BUSINESS WEATHER LOCAL",
         "KIDS": "KIDS JUNIOR TOONS PLAY", "MUSIC": "MUSIC HITS CLASSIC DANCE", "DOCUMENTARY": "HISTORY NATURE SCIENCE TRAVEL", "PPV EVENTS": "EVENT BOX"}
WORDS = "NORTH RIVER METRO PRIME NOVA ATLAS ORION CORAL VISTA EMBER ARENA SUMMIT HARBOUR LUMEN COMET ECHO CEDAR DELTA FALCON GRANITE".split()
LONG = ["SPORT MAIN EVENT", "CINEMA ACTION & ADVENTURE", "ONE NORTHERN COUNTIES", "SPORT CRICKET AND TENNIS"]
MARKS = ["", " HD", " ᴴᴰ", " FHD", " ᶠᴴᴰ", " ᵁᴴᴰ ³⁸⁴⁰ᴾ", " HEVC", " ᴿᴬᵂ", " SD", " ᴴᴰ ᴴᴱⱽᶜ"]
import functools, random
CATS = ["4K| ᵁᴴᴰ ³⁸⁴⁰ᴾ"] + [f"{p}| {k}{' ᴴᴰ' if i % 3 == 1 else ''}" for p in PLACES for i, k in enumerate(KINDS)]
@functools.lru_cache(None)
def big_live(base):
    r = random.Random(1); out = []; per = 58000 // len(CATS)
    for ci, c in enumerate(CATS):
        p, k = c.split("| "); k = k.replace(" ᴴᴰ", ""); kinds = KINDS.get(k, "SPORT CINEMA MAX ULTRA").split()
        for j in range(per):
            i = len(out) + 1
            name = f"##### {c.replace('|', '')} #####" if j % 90 == 0 else f"{p}| {r.choice(WORDS)} {r.choice(kinds)} {j % 40 + 1}{r.choice(MARKS)}" if p != "4K" else f"4K: {r.choice(WORDS)} {r.choice(kinds)} {j % 40 + 1} ᵁᴴᴰ ³⁸⁴⁰ᴾ{' (LIVE-EVENT)' if j % 7 == 0 else ''}"
            if j % 5 == 3: name = f"{p}{':' if p == '4K' else '|'} {r.choice(WORDS)} {LONG[j // 5 % 4]}{' ᵁᴴᴰ ³⁸⁴⁰ᴾ' if p == '4K' else ' FHD'}"
            out.append({"num": i, "stream_id": i, "name": name, "category_id": str(ci + 1), "stream_icon": f"{base}/art/channel-{i % 12 + 1}.png", "epg_channel_id": f"big{i}" if i <= 3000 else "", "tv_archive": 1 if i % 3 == 0 else 0, "tv_archive_duration": "7"})
    return json.dumps(out).encode()
@functools.lru_cache(None)
def big_films(base):
    r = random.Random(2); A = "The Last,Midnight,Paper,Glass,Silent,Orbit,Echo,Northern,Golden,Broken,Hidden,Crimson".split(","); B = "Signal,Harbour,Lanterns,City,Tide,Run,Valley,Road,Winter,Garden,Kingdom,Letter".split(",")
    return json.dumps([{"stream_id": 100 + i, "name": f"{r.choice(['EN', 'NL', 'DE', 'FR', '4K-EN'])} - {r.choice(A)} {r.choice(B)} {'' if r.random() < .6 else r.randint(2, 4)} ({r.randint(1970, 2026)})".replace("  ", " "), "category_id": str(i % 60 + 1), "stream_icon": f"{base}/art/movie-{i % 8 + 1}.png", "rating": f"{r.uniform(3, 9):.1f}", "added": str(1600000000 + r.randint(0, 190000000)), "container_extension": "mkv" if i % 2 else "mp4"} for i in range(90000)]).encode()
@functools.lru_cache(None)
def big_series(base):
    r = random.Random(3); return json.dumps([{"series_id": 200 + i, "name": f"{r.choice(['EN', 'NL', 'DE'])} - {r.choice(['Signal Lost', 'Harbour Lights', 'Cold Water', 'The Relay', 'Night Shift'])} {i % 90 + 1} ({r.randint(1990, 2026)})", "category_id": str(i % 40 + 1), "cover": f"{base}/art/series-{i % 2 + 1}.png", "rating": f"{r.uniform(3, 9):.1f}", "plot": "A coastal town, a missing ship, and a radio that only answers at night.", "last_modified": str(1600000000 + r.randint(0, 190000000))} for i in range(20000)]).encode()
@functools.lru_cache(None)
def big_guide():
    x = ['<?xml version="1.0"?><tv>']; f = lambda s: time.strftime("%Y%m%d%H%M%S +0000", time.gmtime(s)); names = [t for v in SH.values() for t in v]; now = int(time.time()) // 3600 * 3600 - 6 * 3600
    for i in range(1, 3001): x.append(f'<channel id="big{i}"><display-name>Channel {i}</display-name></channel>')
    for i in range(1, 3001):
        t = now - i % 4 * 900
        for k in range(36):
            d = [1800, 3600, 2700, 3600, 5400][(k + i) % 5]; n = names[(k * 7 + i) % len(names)]; x.append(f'<programme start="{f(t)}" stop="{f(t + d)}" channel="big{i}"><title>{n}</title><desc>A new episode of {n}.</desc></programme>'); t += d
    return "".join(x + ["</tv>"]).encode()
VIPS = {"live": [("901", "VIP| UK: SPORTS"), ("902", "VIP| CINEMA ᵁᴴᴰ"), ("903", "UK| SPORTS ⱽᴵᴾ"), ("904", "VIP| NOTHING IN IT")], "vod": [("901", "VIP| NEW FILMS")], "series": [("901", "VIP| BOX SETS")]}
def with_vip(a, rows, asked):
    """Packages of things that have a category of their own too, told in one of four ways (cfg vip)."""
    mode = int(cfg["vip"]); kind = "live" if "live" in a else "vod" if "vod" in a else "series"
    if a.endswith("categories"): return [{"category_id": i, "category_name": n} for i, n in VIPS[kind]] + rows
    def packs(k): return [i for i, every in (("901", 4), ("902", 5), ("903", 7)) if k % every == 1 and (kind == "live" or i == "901")]
    if mode == 3 and asked: return [r for k, r in enumerate(rows) if asked in packs(k) or asked == r["category_id"]]
    if mode == 1: return [r | {"category_ids": [int(r["category_id"])] + [int(i) for i in packs(k)]} for k, r in enumerate(rows)]
    if mode == 2: return [x for k, r in enumerate(rows) for x in [r] + [r | {"category_id": i} for i in packs(k)]]
    return rows
FILMS = "ACTION,COMEDY,DRAMA,THRILLER,HORROR,SCI-FI,ROMANCE,FAMILY,WESTERN,DOCUMENTARY".split(",")
MADE = {}
def made(a, base):
    """Written once and kept: making these lists takes a slow machine longer than the app waits for an answer."""
    with MAKING:
        if a not in MADE: MADE[a] = big_guide() if a == "guide" else BIG[a](base)
    return MADE[a]
BIG = {"get_live_categories": lambda b: json.dumps([{"category_id": str(i + 1), "category_name": c} for i, c in enumerate(CATS)]).encode(), "get_live_streams": big_live,
       "get_vod_categories": lambda b: json.dumps([{"category_id": str(i + 1), "category_name": f"{['EN', 'NL', 'DE', 'FR', '4K', 'TR'][i // 10]}| {FILMS[i % 10]}"} for i in range(60)]).encode(), "get_vod_streams": big_films,
       "get_series_categories": lambda b: json.dumps([{"category_id": str(i + 1), "category_name": f"{['EN', 'NL', 'DE', 'FR'][i // 10]}| {FILMS[i % 10]}"} for i in range(40)]).encode(), "get_series": big_series}

ThreadingHTTPServer.daemon_threads = True
ThreadingHTTPServer.scheme = "http"
# The same provider over https on the next port, with a certificate made on the spot.
import ssl, subprocess, tempfile
pem = os.path.join(tempfile.mkdtemp(), "mock.pem")
subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "3", "-subj", "/CN=127.0.0.1", "-keyout", pem + ".key", "-out", pem], check=True, capture_output=True)
class Secure(ThreadingHTTPServer):
    scheme = "https"
    def finish_request(self, request, client_address):
        # The handshake belongs to the connection's own thread.
        try: request.do_handshake()
        except OSError: return
        super().finish_request(request, client_address)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(pem, pem + ".key")
secure = Secure(("0.0.0.0", port + 1), H)
secure.socket = ctx.wrap_socket(secure.socket, server_side=True, do_handshake_on_connect=False)
threading.Thread(target=secure.serve_forever, daemon=True).start()
ThreadingHTTPServer(("0.0.0.0", port), H).serve_forever()
