#!/usr/bin/env python3
"""The app brings a newer version of itself: "Update now", what Android asks then, and that everything is still there afterwards.
The two APKs are made with the releases page at http://10.0.2.2:8770. Usage: own_update_test.py OUT_DIR OLD.apk NEW.apk NAME BUILD"""
import os, re, subprocess, sys, threading, time, urllib.request
import xml.etree.ElementTree as E
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

OUT, OLD, NEW, NAME, BUILD = sys.argv[1:6]
PKG, SERVER = "com.riggyiptv.app", "http://10.0.2.2:8765"
os.makedirs(OUT, exist_ok=True)
bad, asked, mode = 0, [], "good"


class Page(BaseHTTPRequestHandler):
    """The page of the releases, as GitHub has it."""
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_HEAD(self): self.answer(False)
    def do_GET(self): self.answer(True)
    def answer(self, body):
        asked.append(f"{self.command} {self.path}")
        if self.path == "/releases/latest": self.send_response(302); self.send_header("Location", f"/releases/tag/v{NAME}-build{BUILD}"); self.send_header("Content-Length", "0"); self.end_headers(); return
        if self.path == f"/releases/download/v{NAME}-build{BUILD}/RiggyIPTV.apk":
            self.send_response(302); self.send_header("Location", "/file"); self.send_header("Content-Length", "0"); self.end_headers(); return
        if self.path != "/file" or mode == "none": self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
        b = open(OLD if mode == "wrong" else NEW, "rb").read()
        self.send_response(200); self.send_header("Content-Type", "application/octet-stream"); self.send_header("Content-Length", str(len(b))); self.end_headers()
        if not body: return
        try:
            # Slow enough to be seen coming, and cut off in the middle once.
            for i in range(0, len(b) // 2 if mode == "cut" else len(b), 1 << 19): self.wfile.write(b[i:i + (1 << 19)]); time.sleep(2.5 if mode == "slow" else .12)
        except OSError: pass
        if mode == "cut": self.close_connection = True


threading.Thread(target=ThreadingHTTPServer(("0.0.0.0", 8770), Page).serve_forever, daemon=True).start()


def adb(*a, t=180):
    try: return subprocess.run(["adb", *a], capture_output=True, timeout=t).stdout
    except subprocess.TimeoutExpired: return b""


def sh(c): return adb("shell", c).decode("utf8", "replace").strip()
def say(*a): print(time.strftime("%H:%M:%S"), *a, flush=True); print(time.strftime("%H:%M:%S"), *a, file=open(OUT + "/own.txt", "a"))
shots = 0
def shot(n):
    global shots
    shots += 1; open(f"{OUT}/{shots:02d}-{n}.png", "wb").write(adb("exec-out", "screencap -p"))


def ok(what, yes, more=""):
    global bad
    bad += 0 if yes else 1
    say("ok   " if yes else "FAIL ", what, more)
    return yes


def nodes():
    sh("rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml")
    try: return [(" ".join(filter(None, [n.get("text"), n.get("content-desc")])), [int(x) for x in re.findall(r"-?\d+", n.get("bounds"))]) for n in E.fromstring(adb("exec-out", "cat /sdcard/u.xml")).iter("node")]
    except E.ParseError: return []


def words(): return " | ".join(t for t, _ in nodes() if t)


def tap(text, tries=8, exact=False):
    for _ in range(tries):
        for t, b in nodes():
            if (t.strip().lower() == text.lower() if exact else text.lower() in t.lower()) and b[2] > b[0] and b[3] > b[1]:
                sh(f"input tap {(b[0] + b[2]) // 2} {(b[1] + b[3]) // 2}"); return True
        time.sleep(1)
    say("      not there:", text); return False


def key(*k):
    for x in k: sh(f"input keyevent {x}"); time.sleep(.7)


def field(name, text):
    if not tap(name): return
    time.sleep(1.5); sh(f"input text '{text}'"); time.sleep(.8); sh("input keyevent 66"); time.sleep(1.2)


def there(text): return any(text.lower() in t.lower() for t, _ in nodes())
def until(text, secs):
    end = time.time() + secs
    while time.time() < end:
        if there(text): return True
        time.sleep(1.5)
    return False


def version(): return re.search(r"versionName=(\S+)", sh(f"dumpsys package {PKG}") or "versionName=?").group(1)
def begin():
    sh(f"am force-stop {PKG}"); time.sleep(1); sh(f"am start -W -n {PKG}/.MainActivity")


api = int(sh("getprop ro.build.version.sdk"))
say(f"== Android {sh('getprop ro.build.version.release')}, from", OLD, "to", NAME)
# On old Androids one switch is for all apps, and whoever has used Downloader has turned it on.
if api < 26: sh("settings put secure install_non_market_apps 1")
sh("settings put global package_verifier_enable 0; settings put global verifier_verify_adb_installs 0")
adb("uninstall", PKG); adb("logcat", "-b", "all", "-c")
ok("it's installed", b"Success" in adb("install", "-r", OLD))
for i in sh("ime list -s").split(): sh(f"ime disable {i}")
begin(); time.sleep(16)
for way in (lambda: key(23), lambda: tap("Add Playlist", 1), lambda: tap("Add playlist", 1), lambda: tap("Add a playlist", 1)):
    way(); time.sleep(2.5)
    if there("Server address"): break
field("Server address", SERVER); field("Username", "u"); field("Password", "p")
tap("Sign in and save"); time.sleep(10); shot("in")
was = version()
for i in range(24):
    if any(a.endswith("/latest") for a in asked): break
    if i % 3 == 0: shot("waits")
    time.sleep(3)
ok("it finds that there's a newer one", any(a.endswith("/latest") for a in asked), " ".join(asked))
for i in range(3): shot("told"); time.sleep(1)


def to_settings():
    """The remote goes along the foot of the home page to Settings, and up into its list."""
    for _ in range(3):
        if there(f"Update to {NAME}"): return True
        key(20, 20)
        for _ in range(9):
            if there(f"Update to {NAME}"): return True
            key(22)
    return there(f"Update to {NAME}")


ok("it's on the home page, under Settings", to_settings()); shot("home")

# What goes wrong is told, and can be tried again.
mode = "none"
key(23); ok("a file that isn't there is told", until("couldn't be downloaded", 25)); shot("none")
mode = "wrong"
tap("Try again", 8, True); ok("one that isn't newer isn't taken", until("isn't the new version", 40)); shot("wrong")
mode = "cut"
tap("Try again", 8, True); ok("nor is half of one", until("couldn't be downloaded", 40)); shot("cut")
mode = "slow"
tap("Try again", 8, True); time.sleep(3); shot("coming"); tap("Stop", 8, True); ok("it can be stopped", until("Update now", 12)); shot("stopped")
mode = "good"

tap("Update now", 8, True)
end, seen, opened = time.time() + 240, [], False
while time.time() < end:
    w = words(); low = w.lower()
    if not seen or seen[-1] != w: seen.append(w); shot("step"); say("      now:", w[:90], "…", w[-170:])
    if version() != was and ("app installed" in low or "open" in low): opened = tap("Open", 3, True); break
    if "unknown apps from this source" in low or "install unknown apps" in low and "settings" in low and "cancel" in low: tap("Settings", 2, True); time.sleep(3)
    elif "do you want to" in low or "want to update" in low or "existing application" in low or "want to install" in low: (tap("Install", 1, True) or tap("Update", 1, True)); time.sleep(4)
    elif "allow from this source" in low or "install unknown apps" in low:
        # The page where this app is allowed to, with a switch: and then back to Android's question.
        if ": allow" in sh(f"cmd appops get {PKG} REQUEST_INSTALL_PACKAGES"): key(4)
        elif not tap("Allow from this source", 1) and not tap("RiggyIPTV", 1, True): key(23)
        time.sleep(2)
        say("      may it:", sh(f"cmd appops get {PKG} REQUEST_INSTALL_PACKAGES").replace("\n", " "))
    elif api >= 26 and not sh(f"pidof {PKG}") and version() == was and ": allow" in sh(f"cmd appops get {PKG} REQUEST_INSTALL_PACKAGES"):
        # Android 11 closes an app that it has just allowed to bring others. Whoever opens it again finds the update going on.
        say("      Android closed it; it's opened again"); sh(f"am start -W -n {PKG}/.MainActivity"); time.sleep(6)
    time.sleep(1.5)
ok("the new one is on", version() == NAME, version()); shot("done")
if not opened: begin()
time.sleep(16); shot("opened"); w = words()
ok("the playlist is there", "channels" in w and "dd a playlist" not in w and "dd playlist" not in w, w[:300])
time.sleep(50); n = len([a for a in asked if a.endswith("/latest")])
ok("and it isn't offered again", not there(f"Update to {NAME}"), f"asked {n} times"); shot("after")
left = sh(f"run-as {PKG} ls cache/update 2>&1; ls /sdcard/Android/data/{PKG}/cache/update 2>&1")
say("      left behind:", left)
c = [l for l in adb("logcat", "-d", "-b", "crash").decode("utf8", "replace").splitlines() if PKG in l]
ok("nothing crashed", not c, "\n".join(c)[:900])
say(f"{bad} failed")
