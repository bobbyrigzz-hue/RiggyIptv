#!/usr/bin/env python3
"""A pretend Xtream provider with the awkward habits of real ones, for testing the player.

  - ONE connection per account: a second one is answered 401, and the slot stays taken for LINGER
    seconds after a connection closes;
  - every stream address answers with a redirect to a single-use token address;
  - films support byte ranges, and optionally drop the connection part-way;
  - live channels are endless MPEG-TS sent at playing speed after a short burst;
  - catch-up is plain MPEG-TS without a length (no ranges), starting at the minute asked for.

Usage: mock_provider.py PORT MEDIA_DIR [TLS_PORT CERT KEY]     (MEDIA_DIR has live.ts, movie.mp4, movie.mkv, catchup.ts, epg table made here)
With a certificate the same provider also answers on https. "move=1" sends every stream on from http to https, "move=-1" from https to http.
"wrap=8" lets a channel's clock start again after eight seconds, "leap=8" lets it jump on by twenty.
"vip" adds packages made of channels and films that have a category of their own too, and tells it as panels do: 1 with a list of
categories, 2 with a line for each, 3 only when asked for the package, 4 not at all (it answers everything with the whole list).
"down=1": the provider answers nothing but errors.
"days" is how long recordings are kept, "named" for how many of those days there are programme names.
GET /_stats  -> {"connections":…, "refused":…, "overlaps":…}     GET /_set?linger=1.5&drop=0
"""
import base64, datetime, json, mmap, os, random, re, secrets, ssl, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

port, media = int(sys.argv[1]), sys.argv[2]
tls = int(sys.argv[3]) if len(sys.argv) > 5 else 0
cfg = {"linger": 1.0, "drop": 0, "livedrop": 0, "limit": 1, "big": 0, "heavy": 0, "weather": "partlycloudy_night", "move": 0, "days": 7, "named": 5, "wrap": 0, "leap": 0, "vip": 0, "down": 0, "line": 0, "lose": 0, "spoil": 0, "more": 0}
lock = threading.Lock()
active, released, tokens = 0, 0.0, {}
stats = {"connections": 0, "refused": 0, "log": []}
TS = 188
CATCHUP_SECS = 600   # length of catchup.ts

FILES = {}
def whole(name):
    """The file as bytes, without reading it all."""
    if name not in FILES:
        f = open(os.path.join(media, name), "rb"); FILES[name] = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
    return FILES[name]

def take():
    global active
    with lock:
        if cfg["limit"] and (active >= cfg["limit"] or time.time() - released < cfg["linger"]):
            stats["refused"] += 1; return False
        active += 1; stats["connections"] += 1; return True

def give():
    global active, released
    with lock: active -= 1; released = time.time()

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

    def base(self): return ("https" if isinstance(self.connection, ssl.SSLSocket) else "http") + "://" + self.headers["Host"]
    def on(self, path):
        host = self.headers["Host"].split(":")[0]
        if tls and cfg["move"]: return (f"https://{host}:{tls}" if cfg["move"] > 0 else f"http://{host}:{port}") + path
        return self.base() + path

    def do_GET(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}; p = u.path
        if p == "/_stats": return self.js(stats | {"active": active, "tls": tls})
        if p == "/_reset": stats.update(connections=0, refused=0, log=[]); return self.js(cfg)
        if p == "/_set":
            for k, v in q.items(): cfg[k] = v if k == "weather" else float(v)
            return self.js(cfg)
        if p in ("/player_api.php", "/xmltv.php"):
            # When each list was asked for, and when the app had read all of it.
            t = time.time(); print(f"{t:.2f} asked  {q.get('action', p)}", flush=True)
            self.api(q) if p == "/player_api.php" else self.guide()
            print(f"{time.time():.2f} given  {q.get('action', p)} in {time.time() - t:.2f} s", flush=True); return
        if p == "/list.m3u": return self.raw(made("m3u", self.base()), "audio/x-mpegurl")
        if p == "/weather":
            if cfg["weather"] == "none": return self.no(503)
            h = int(time.time()) // 3600 * 3600
            return self.js({"v": 1, "hours": [{"t": h + i * 3600, "c": round(14.4 - i * .4, 1), "w": 4.6, "g": 215, "h": 64, "p": 1016, "s": cfg["weather"]} for i in range(12)]})
        if p.startswith("/art/"):
            f = os.path.join(media, "art", os.path.basename(p))
            if not os.path.exists(f): return self.no(404)
            b = open(f, "rb").read()
            self.send_response(200); self.send_header("Content-Type", "image/png"); self.send_header("Content-Length", str(len(b))); self.end_headers(); return self.wfile.write(b)
        if re.match(r"^/(live|movie|series|timeshift)/", p):
            t = secrets.token_hex(8); tokens[t] = self.path
            stats["log"].append(p)
            self.send_response(302); self.send_header("Location", self.on(f"/t/{t}/x")); self.send_header("Content-Length", "0"); self.send_header("Connection", "close"); self.end_headers(); self.close_connection = True; return
        if p.startswith("/t/"):
            real = tokens.pop(p.split("/")[2], None)
            if not real: return self.no(403)
            rng = self.headers.get("Range", "-")
            if not take(): print(f"{time.time():.2f} busy   {urlparse(real).path} {rng} active={active}", flush=True); return self.no(401)
            print(f"{time.time():.2f} open   {urlparse(real).path} {rng}", flush=True)
            try: self.stream(urlparse(real).path)
            except (BrokenPipeError, ConnectionResetError, ssl.SSLError): pass
            finally: print(f"{time.time():.2f} closed {urlparse(real).path} {rng}", flush=True); give(); self.close_connection = True
            return
        self.no(404)

    def stream(self, p):
        self.connection.settimeout(60)
        if "/live/" in p:
            sid = int(re.search(r"/(\d+)\.\w+$", p).group(1))
            if sid == 99: self.send_response(404); self.end_headers(); return
            # "heavy" is what a 4K channel sends: 25 Mbit/s, three minutes of it.
            heavy = cfg["heavy"] and os.path.exists(os.path.join(media, "heavy.ts"))
            # Six channels that aren't in the list are in the other kinds of picture and sound there are.
            kind = {21: "hevc", 22: "mp2", 23: "ac3", 24: "eac3", 26: "mpeg2", 27: "mp3"}.get(sid) if not cfg["big"] else None
            if kind and not os.path.exists(os.path.join(media, kind + ".ts")): kind = None
            data = whole(kind + ".ts" if kind else "heavy.ts" if heavy else "live.ts"); secs = 20 if kind else 180 if heavy else 60
            self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.send_header("Connection", "close"); self.end_headers()
            rate = len(data) / secs; began = time.time(); sent = 0; burst = rate * 3
            off = 0 if heavy else int(began % secs * rate) // TS * TS
            if cfg["wrap"]: off = int((secs - cfg["wrap"]) * rate) // TS * TS
            leap = 0; r, line, last = random.Random(sid), 0.0, began
            if cfg["leap"]: off = 0; leap = int(cfg["leap"] * rate) // TS * TS
            while True:
                if cfg["livedrop"] and time.time() - began > cfg["livedrop"]: return
                now = time.time(); due = (now - began) * rate + burst - sent
                # "line=0.8": no more comes through than eight tenths of what the channel needs. "lose=0.01": so many of its packets never come.
                if cfg["line"]: line = min(line + (now - last) * rate * cfg["line"], rate); last = now; due = min(due, line)
                if due < TS * 50: time.sleep(0.03); continue
                n = min(int(due) // TS * TS, len(data) - off)
                if leap and sent < leap: n = min(n, leap - sent)
                out = data[off:off + n]
                if cfg["lose"] and sent > rate * 2: out = b"".join(out[i:i + TS] for i in range(0, n, TS) if r.random() >= cfg["lose"])
                # "spoil=0.01": nothing is missing, but in so many there's something else than there was.
                if cfg["spoil"] and sent > rate * 2:
                    out = bytearray(out)
                    for i in range(0, n, TS):
                        if r.random() < cfg["spoil"]: out[i + 60:i + 100] = r.randbytes(40)
                self.wfile.write(out); sent += n; line -= n; off = (off + n) % len(data)
                if leap and sent == leap: off += int(20 * rate) // TS * TS; leap = 0
        if "/timeshift/" in p:
            m = re.search(r"/timeshift/[^/]+/[^/]+/(\d+)/(\d{4}-\d\d-\d\d):(\d\d)-(\d\d)/(\d+)\.(\w+)$", p)
            if not m or m.group(6) != "ts": self.send_response(404); self.end_headers(); return
            data = open(os.path.join(media, "catchup.ts"), "rb").read()
            minute = int(m.group(3)) * 60 + int(m.group(4))
            off = int(len(data) * ((minute % 10) * 60 / CATCHUP_SECS)) // TS * TS
            self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.send_header("Connection", "close"); self.end_headers()
            for i in range(off, len(data), 65536 // TS * TS): self.wfile.write(data[i:i + 65536 // TS * TS])
            return
        ext = p.rsplit(".", 1)[-1]
        f = os.path.join(media, "movie." + ext)
        # A film with DTS sound, on its own and as it is on discs.
        if "/movie/" in p and "/900." in p: f = os.path.join(media, "dts." + ext)
        # Films and episodes in several languages.
        if re.search(r"/9[05][12]\.mkv$", p): f = os.path.join(media, "words.mkv")
        size = os.path.getsize(f); a = 0
        r = re.match(r"bytes=(\d+)-", self.headers.get("Range", ""))
        if r: a = int(r.group(1))
        if a >= size: self.send_response(416); self.end_headers(); return
        self.send_response(206 if r else 200)
        self.send_header("Content-Type", "video/mp4"); self.send_header("Accept-Ranges", "bytes")
        if r: self.send_header("Content-Range", f"bytes {a}-{size-1}/{size}")
        self.send_header("Content-Length", str(size - a)); self.send_header("Connection", "close"); self.end_headers()
        with open(f, "rb") as fh:
            fh.seek(a); sent = 0
            while True:
                b = fh.read(65536)
                if not b: return
                if cfg["drop"] and sent > cfg["drop"]: self.connection.close(); return
                self.wfile.write(b); sent += len(b)

    # ---- catalogue ----
    CH = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "catalogue.json")))
    def api(self, q):
        a = q.get("action", ""); base = self.base()
        if cfg["down"]: return self.no(503)
        if cfg["vip"] and a in BIG:
            rows = json.loads(made(a, base)) if cfg["big"] else self.small(a, base)
            return self.js(with_vip(a, rows, q.get("category_id")))
        if cfg["big"] and a in BIG: return self.raw(made(a, base))
        if a in BIG: return self.js(self.small(a, base))
        if not a:
            return self.js({"user_info": {"auth": 1, "status": "Active", "exp_date": str(int(time.time()) + 90 * 86400), "max_connections": str(int(cfg["limit"]) or 5), "active_cons": "0", "allowed_output_formats": ["m3u8", "ts"]}, "server_info": {"timezone": "UTC"}})
        if a == "get_vod_info":
            # The first has everything, the next a wide picture that isn't there, and some have next to nothing.
            i = int(q.get("vod_id", 100)) - 100
            if i % 4 == 3: return self.js({"info": [], "movie_data": {}})
            info = {"plot": "When a deep-space relay station picks up a message that shouldn't exist, its last engineer has one night to decide whether to answer.", "genre": "Sci-Fi, Thriller", "cast": "Ava Morgan, Daniel Reyes, Priya Shah", "director": "Lena Hart", "duration_secs": 7440, "releasedate": "2025-03-14", "mpaa_rating": "12A"}
            if i % 4 != 2: info["backdrop_path"] = [f"{base}/art/backdrop-{1 if i % 4 == 0 else 7}.png"]
            if i % 3 == 0: info["youtube_trailer"] = "aqz-KE-bpKQ"
            return self.js({"info": info, "movie_data": {}})
        if a == "get_series_info":
            i = int(q.get("series_id", 200)) - 200
            info = {"plot": "A coastal town, a missing ship, and a radio that only answers at night.", "genre": "Mystery, Drama", "cast": "Mara Quinn, Tom Ellery", "releaseDate": "2025-01-09"}
            if i % 2 == 0: info["backdrop_path"] = [f"{base}/art/backdrop-9.png"]
            if i % 2 == 0: info["youtube_trailer"] = "https://www.youtube.com/watch?v=aqz-KE-bpKQ"
            # Every series has episodes of its own. New ones come out for the first ("/_set?more=1").
            more = ["Home Again", "The Last Watch"][:int(cfg["more"])] if i == 0 else []
            part = lambda s, names: [{"id": str(300 + 20 * s + k + 1000 * i), "episode_num": k + 1, "title": t, "season": s, "container_extension": "mp4", "info": {"duration_secs": 3000, "plot": "New evidence washes ashore."}} for k, t in enumerate(names)]
            return self.js({"info": info, "seasons": [{"season_number": 1, "name": "Season 1"}, {"season_number": 2, "name": "Season 2"}], "episodes": {"1": part(1, ["Pilot", "The Relay", "Dead Air", "Static"]), "2": part(2, ["Low Water", "The Second Light", "Fog", "Signal Found", "Home Port", "North by Night"] + more)}})
        if a == "get_simple_data_table":
            i = int(q.get("stream_id", 1)); e = lambda s: base64.b64encode(s.encode()).decode(); out = []
            for s, t, title in shows(i, cfg["named"]): 
                d = datetime.datetime.fromtimestamp(s, datetime.timezone.utc)
                out.append({"title": e(title), "description": e(f"A new episode of {title}."), "start": d.strftime("%Y-%m-%d %H:%M:%S"), "start_timestamp": str(s), "stop_timestamp": str(t), "has_archive": 1 if t < time.time() else 0})
            return self.js({"epg_listings": out})
        self.js([])
    def small(self, a, base):
        cats = []
        for c in self.CH["channels"]:
            if c[3] not in cats: cats.append(c[3])
        if a == "get_live_categories": return [{"category_id": str(i + 1), "category_name": c} for i, c in enumerate(cats)]
        if a == "get_live_streams":
            # (One of them is there in other kinds of picture too.)
            return [{"num": i + 1, "stream_id": i + 1, "name": c[0], "category_id": str(cats.index(c[3]) + 1), "stream_icon": f"{base}/art/channel-{i+1}.png", "epg_channel_id": f"ch{i+1}", "tv_archive": 1 if i % 3 != 2 else 0, "tv_archive_duration": str(int(cfg["days"]))} for i, c in enumerate(self.CH["channels"])] + [{"num": n, "stream_id": n, "name": "Wild Earth " + k, "category_id": str(cats.index("Documentaries") + 1), "stream_icon": f"{base}/art/channel-7.png", "epg_channel_id": "ch7", "tv_archive": 0, "tv_archive_duration": "0"} for n, k in ((13, "ᵁᴴᴰ"), (14, "HD"))]
        if a == "get_vod_categories": return [{"category_id": "1", "category_name": "VOD | EN - LATEST RELEASES & NEW FILMS"}, {"category_id": "2", "category_name": "VOD | EN - THRILLERS"}]
        if a == "get_vod_streams": return [{"stream_id": 100 + i, "name": f"{m[0]} ({m[1]})", "category_id": str(i % 2 + 1), "stream_icon": f"{base}/art/movie-{i+1}.png", "rating": str(6.4 + i * .3), "container_extension": "mkv" if i % 2 else "mp4"} for i, m in enumerate(self.CH["movies"])] + [{"stream_id": 130, "name": f"4K - {self.CH['movies'][0][0]} ({self.CH['movies'][0][1]})", "category_id": "2", "stream_icon": f"{base}/art/movie-1.png", "rating": "", "container_extension": "mkv"}]
        if a == "get_series_categories": return [{"category_id": "1", "category_name": "SERIES | EN - DRAMA & CRIME"}]
        if a == "get_series": return [{"series_id": 200 + i, "name": s[0], "category_id": "1", "cover": f"{base}/art/series-{i+1}.png", "rating": "8.1", "plot": "A coastal town, a missing ship, and a radio that only answers at night.", "last_modified": str(1766000000 - 86400 * i + int(cfg["more"]) * 86400 * (i == 0))} for i, s in enumerate(self.CH["series"])]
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
    names = SH[H.CH["channels"][(i - 1) % 12][3]]; now = int(time.time()); t = int(now - days * 86400) // 3600 * 3600; k = i; out = []
    while t < now + 12 * 3600:
        d = [1800, 3600, 2700, 3600, 5400][k % 5]; out.append((t, t + d, names[k % len(names)])); t += d; k += 1
    return out

# ---- a playlist as large and as untidy as real ones: 58,000 channels, 90,000 films, 20,000 series ("/_set?big=1", or a part of it: "big=0.05")
PLACES = "UK US NL DE FR ES IT PT TR PL RO SE NO DK GR CA IE AU BE CH AT AL EX-YU LATAM AR IN PK BR".split()
KINDS = {"ENTERTAINMENT": "ONE TWO PLUS LIFE GOLD", "SPORTS": "SPORT ARENA MATCH RACING GOLF", "MOVIES": "CINEMA ACTION COMEDY DRAMA PREMIERE", "NEWS": "NEWS WORLD BUSINESS WEATHER LOCAL",
         "KIDS": "KIDS JUNIOR TOONS PLAY", "MUSIC": "MUSIC HITS CLASSIC DANCE", "DOCUMENTARY": "HISTORY NATURE SCIENCE TRAVEL", "PPV EVENTS": "EVENT BOX"}
WORDS = "NORTH RIVER METRO PRIME NOVA ATLAS ORION CORAL VISTA EMBER ARENA SUMMIT HARBOUR LUMEN COMET ECHO CEDAR DELTA FALCON GRANITE".split()
LONG = ["SPORT MAIN EVENT", "CINEMA ACTION & ADVENTURE", "ONE NORTHERN COUNTIES", "SPORT CRICKET AND TENNIS"]
MARKS = ["", " HD", " ᴴᴰ", " FHD", " ᶠᴴᴰ", " ᵁᴴᴰ ³⁸⁴⁰ᴾ", " HEVC", " ᴿᴬᵂ", " SD", " ᴴᴰ ᴴᴱⱽᶜ"]
import random
CATS = ["4K| ᵁᴴᴰ ³⁸⁴⁰ᴾ"] + [f"{p}| {k}{' ᴴᴰ' if i % 3 == 1 else ''}" for p in PLACES for i, k in enumerate(KINDS)]
def big_live(base):
    r = random.Random(1); out = []; per = max(12, int(58000 * cfg["big"]) // len(CATS))
    for ci, c in enumerate(CATS):
        p, k = c.split("| "); k = k.replace(" ᴴᴰ", ""); kinds = KINDS.get(k, "SPORT CINEMA MAX ULTRA").split()
        for j in range(per):
            i = len(out) + 1
            name = f"##### {c.replace('|', '')} #####" if j % 90 == 0 else f"{p}| {r.choice(WORDS)} {r.choice(kinds)} {j % 40 + 1}{r.choice(MARKS)}" if p != "4K" else f"4K: {r.choice(WORDS)} {r.choice(kinds)} {j % 40 + 1} ᵁᴴᴰ ³⁸⁴⁰ᴾ{' (LIVE-EVENT)' if j % 7 == 0 else ''}"
            if j % 5 == 3: name = f"{p}{':' if p == '4K' else '|'} {r.choice(WORDS)} {LONG[j // 5 % 4]}{' ᵁᴴᴰ ³⁸⁴⁰ᴾ' if p == '4K' else ' FHD'}"
            out.append({"num": i, "stream_id": i, "name": name, "category_id": str(ci + 1), "stream_icon": f"{base}/art/channel-{i % 12 + 1}.png", "epg_channel_id": f"big{i}" if i <= 3000 else "", "tv_archive": 1 if i % 3 == 0 else 0, "tv_archive_duration": str(int(cfg["days"]))})
    return json.dumps(out).encode()
def big_films(base):
    r = random.Random(2); A = "The Last,Midnight,Paper,Glass,Silent,Orbit,Echo,Northern,Golden,Broken,Hidden,Crimson".split(","); B = "Signal,Harbour,Lanterns,City,Tide,Run,Valley,Road,Winter,Garden,Kingdom,Letter".split(",")
    return json.dumps([{"stream_id": 100 + i, "name": f"{r.choice(['EN', 'NL', 'DE', 'FR', '4K-EN'])} - {r.choice(A)} {r.choice(B)} {'' if r.random() < .6 else r.randint(2, 4)} ({r.randint(1970, 2026)})".replace("  ", " "), "category_id": str(i % 60 + 1), "stream_icon": f"{base}/art/movie-{i % 8 + 1}.png", "rating": f"{r.uniform(3, 9):.1f}", "added": str(1600000000 + r.randint(0, 190000000)), "container_extension": "mkv" if i % 2 else "mp4"} for i in range(int(90000 * cfg["big"]))]).encode()
def big_series(base):
    r = random.Random(3); return json.dumps([{"series_id": 200 + i, "name": f"{r.choice(['EN', 'NL', 'DE'])} - {r.choice(['Signal Lost', 'Harbour Lights', 'Cold Water', 'The Relay', 'Night Shift'])} {i % 90 + 1} ({r.randint(1990, 2026)})", "last_modified": str(1600000000 + r.randint(0, 190000000)), "category_id": str(i % 40 + 1), "cover": f"{base}/art/series-{i % 2 + 1}.png", "rating": f"{r.uniform(3, 9):.1f}", "plot": "A coastal town, a missing ship, and a radio that only answers at night.", "last_modified": str(1600000000 + r.randint(0, 190000000))} for i in range(int(20000 * cfg["big"]))]).encode()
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
TALK = "In the harbour town nobody sleeps while the light on the breakwater turns the wrong way round; the crew of the last ferry has a theory, the mayor has another, and a visitor from the north seems to know more than either of them is ready to hear tonight."
def big_guide():
    x = ['<?xml version="1.0"?><tv>']; f = lambda s: time.strftime("%Y%m%d%H%M%S +0000", time.gmtime(s)); names = [t for v in SH.values() for t in v]; now = int(time.time()) // 3600 * 3600 - 6 * 3600
    for i in range(1, 3001): x.append(f'<channel id="big{i}"><display-name>Channel {i}</display-name></channel>')
    for i in range(1, 3001):
        t = now - i % 4 * 900
        for k in range(36):
            d = [1800, 3600, 2700, 3600, 5400][(k + i) % 5]; n = names[(k * 7 + i) % len(names)]; x.append(f'<programme start="{f(t)}" stop="{f(t + d)}" channel="big{i}"><title>{n}</title><desc>A new episode of {n}, number {k} on channel {i}. {TALK}</desc></programme>'); t += d
    return "".join(x + ["</tv>"]).encode()
FILMS = "ACTION,COMEDY,DRAMA,THRILLER,HORROR,SCI-FI,ROMANCE,FAMILY,WESTERN,DOCUMENTARY".split(",")
MADE = {}
MAKING = threading.Lock()
def made(a, base):
    """Written once and kept: making these lists takes a slow machine longer than the app waits for an answer."""
    with MAKING:
        k = (a, base, cfg["big"])
        if k not in MADE: MADE[k] = big_guide() if a == "guide" else big_m3u(base) if a == "m3u" else BIG[a](base)
    return MADE[k]
def big_m3u(b):
    """The same channels and films as one playlist file, and forty episodes of every series."""
    cats = {str(i + 1): c for i, c in enumerate(CATS)}; out = ["#EXTM3U"]
    row = lambda name, logo, group, url, more="": out.append(f'#EXTINF:-1 {more}tvg-name="{name}" tvg-logo="{logo}" group-title="{group}",{name}\n{url}')
    for c in json.loads(big_live(b)): row(c["name"].replace('"', "'"), c["stream_icon"], cats.get(c["category_id"], "Other"), f"{b}/live/u/p/{c['stream_id']}.ts", f'tvg-id="{c["epg_channel_id"]}" ')
    for f in json.loads(BIG["get_vod_streams"](b)): row(f["name"].replace('"', "'"), f["stream_icon"], f"FILMS {f['category_id']}", f"{b}/movie/u/p/{f['stream_id']}.{f['container_extension']}")
    for i in range(int(40000 * cfg["big"])): row(f"Show {i // 40} S{i % 40 // 10 + 1:02d}E{i % 10 + 1:02d}", f"{b}/art/movie-{i % 8 + 1}.png", f"SERIES {i // 400}", f"{b}/series/u/p/{i}.mkv")
    return "\n".join(out).encode()

BIG = {"get_live_categories": lambda b: json.dumps([{"category_id": str(i + 1), "category_name": c} for i, c in enumerate(CATS)]).encode(), "get_live_streams": big_live,
       "get_vod_categories": lambda b: json.dumps([{"category_id": str(i + 1), "category_name": f"{['EN', 'NL', 'DE', 'FR', '4K', 'TR'][i // 10]}| {FILMS[i % 10]}"} for i in range(60)]).encode(), "get_vod_streams": big_films,
       "get_series_categories": lambda b: json.dumps([{"category_id": str(i + 1), "category_name": f"{['EN', 'NL', 'DE', 'FR'][i // 10]}| {FILMS[i % 10]}"} for i in range(40)]).encode(), "get_series": big_series}

ThreadingHTTPServer.daemon_threads = True
if tls:
    safe = ThreadingHTTPServer(("0.0.0.0", tls), H)
    how = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); how.load_cert_chain(sys.argv[4], sys.argv[5])
    safe.socket = how.wrap_socket(safe.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=safe.serve_forever, daemon=True).start()
ThreadingHTTPServer(("0.0.0.0", port), H).serve_forever()
