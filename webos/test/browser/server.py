"""A fake provider for the browser test: an Xtream panel, an M3U list, test video, and the app itself."""
import json, os, base64, time, sys
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs
REPO, MEDIA = sys.argv[1], sys.argv[2]
b64 = lambda s: base64.b64encode(s.encode()).decode()
LIVE_CATS = [{"category_id": "1", "category_name": "News"}, {"category_id": "2", "category_name": "Sport"}]
LIVE = [{"stream_id": i, "num": i, "name": f"Demo Channel {i}", "category_id": "1" if i < 40 else "2", "stream_icon": "", "epg_channel_id": f"c{i}"} for i in range(1, 201)]
LIVE[1]["name"] = '<img src=x onerror=window.PWNED=1> Injected'
VOD = [{"stream_id": 1000 + i, "name": f"Test Movie {i} (2024)", "category_id": "5", "container_extension": "mp4", "rating": "7.4", "stream_icon": ""} for i in range(1, 121)]
SERIES = [{"series_id": 500 + i, "name": f"Sample Series {i}", "category_id": "9", "cover": "", "releaseDate": "2023-01-01", "plot": "A test series used to check the app."} for i in range(1, 13)]
INFO = {"episodes": {str(s): [{"id": f"{s}{e:02d}", "episode_num": e, "season": s, "title": f"Episode title {e}", "container_extension": "mp4", "info": {"plot": "Something happens."}} for e in range(1, 7)] for s in (1, 2)}}
M3U = '#EXTM3U\n#EXTINF:-1 tvg-id="a" group-title="Local",Local One\nBASE/media/live/one.mp4\n#EXTINF:-1 group-title="Films",A Film (2020)\nBASE/movie/a.mp4\n#EXTINF:-1 group-title="Shows",Show S01E01 Pilot\nBASE/series/b.mp4\n'
class H(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def send(self, code, body, ctype='application/json', extra=None):
        self.send_response(code)
        self.send_header('Content-Type', ctype); self.send_header('Content-Length', str(len(body)))
        self.send_header('Access-Control-Allow-Origin', '*')
        for k, v in (extra or {}).items(): self.send_header(k, v)
        self.end_headers()
        try: self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError): pass
    def video(self):
        data = open(MEDIA + '/sample.mp4', 'rb').read(); n = len(data)
        r = self.headers.get('Range')
        if r:
            a, b = r.split('=')[1].split('-'); a = int(a or 0); b = int(b) if b else n - 1
            return self.send(206, data[a:b + 1], 'video/mp4', {'Content-Range': f'bytes {a}-{b}/{n}', 'Accept-Ranges': 'bytes'})
        self.send(200, data, 'video/mp4', {'Accept-Ranges': 'bytes'})
    def do_GET(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}; p = u.path
        if p == '/xt/player_api.php':
            if q.get('username') != 'demo' or q.get('password') != 'secret123': return self.send(200, json.dumps({"user_info": {"auth": 0}}).encode())
            a = q.get('action')
            now = int(time.time())
            r = {None: {"user_info": {"auth": 1, "status": "Active", "exp_date": str(now + 86400 * 200), "allowed_output_formats": ["m3u8", "ts"]}, "server_info": {"timezone": "UTC"}},
                 'get_live_categories': LIVE_CATS, 'get_live_streams': LIVE,
                 'get_vod_categories': [{"category_id": "5", "category_name": "Drama"}], 'get_vod_streams': VOD,
                 'get_series_categories': [{"category_id": "9", "category_name": "Box sets"}], 'get_series': SERIES,
                 'get_series_info': INFO, 'get_vod_info': {"info": {"plot": "A short test pattern film used to check playback and resume."}},
                 'get_short_epg': {"epg_listings": [{"start_timestamp": now - 600, "stop_timestamp": now + 1200, "title": b64("Morning bulletin"), "description": b64("Headlines and weather.")}, {"start_timestamp": now + 1200, "stop_timestamp": now + 3000, "title": b64("The interview"), "description": ""}]}}[a]
            return self.send(200, json.dumps(r).encode())
        if p.startswith('/xt/live/'):
            # channel 3 has no HLS, to exercise the fallback to MPEG-TS
            if p.endswith('/3.m3u8') or p.endswith('/4.m3u8') or p.endswith('/4.ts'): return self.send(404, b'no', 'text/plain')
            return self.video()
        if p.startswith(('/xt/movie/', '/xt/series/', '/media/', '/movie/', '/series/')): return self.video()
        if p == '/list.m3u': return self.send(200, M3U.replace('BASE', 'http://localhost:8099').encode(), 'audio/x-mpegurl')
        for prefix, root in (('/app/', REPO + '/webos/app/'), ('/docs/', REPO + '/docs/')):
            if p.startswith(prefix):
                f = os.path.normpath(root + p[len(prefix):])
                if f.startswith(root) and os.path.isfile(f):
                    t = {'.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.jpg': 'image/jpeg', '.json': 'application/json'}.get(os.path.splitext(f)[1], 'application/octet-stream')
                    return self.send(200, open(f, 'rb').read(), t)
        self.send(404, b'not found', 'text/plain')
class Server(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        pass  # the browser drops video connections when playback stops
Server(('127.0.0.1', 8099), H).serve_forever()
