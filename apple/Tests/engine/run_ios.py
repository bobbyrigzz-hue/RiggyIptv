#!/usr/bin/env python3
"""Runs the self test and takes pictures of every screen in the simulator: run_ios.py APP BASE_URL OUT_DIR"""
import json, os, subprocess, sys, time
app, base, out = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
ID = "com.riggyiptv.app"
def sh(*a, check=True):
    r = subprocess.run(a, capture_output=True, text=True)
    if check and r.returncode: print(a, r.stderr); sys.exit(1)
    return r.stdout
types = json.loads(sh("xcrun", "simctl", "list", "devicetypes", "-j"))["devicetypes"]
rts = [r for r in json.loads(sh("xcrun", "simctl", "list", "runtimes", "-j"))["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
rt = sorted(rts, key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
ok = {d["identifier"] for d in rt.get("supportedDeviceTypes", [])}
def pick(*w): return [t for t in types if t["identifier"] in ok and all(x in t["name"] for x in w)][-1]
print(rt["name"])
def boot(dt):
    u = sh("xcrun", "simctl", "create", "riggy", dt["identifier"], rt["identifier"]).strip()
    sh("xcrun", "simctl", "boot", u); sh("xcrun", "simctl", "bootstatus", u, "-b")
    sh("xcrun", "simctl", "status_bar", u, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100", check=False)
    sh("xcrun", "simctl", "install", u, app)
    return u, os.path.join(sh("xcrun", "simctl", "get_app_container", u, ID, "data").strip(), "Documents")
def shot(u, name): sh("xcrun", "simctl", "io", u, "screenshot", os.path.join(out, name + ".png"), check=False)
failed = 0
phone = pick("iPhone", "Pro Max"); print(phone["name"])
u, docs = boot(phone)
if "--no-test" not in sys.argv:
    sh("xcrun", "simctl", "launch", "--stdout=" + os.path.join(out, "app.log"), "--stderr=" + os.path.join(out, "app.err"), u, ID, "-selfTest", base)
    f = os.path.join(docs, "selftest.txt"); seen = 0; quiet = time.time(); sampled = 0
    while time.time() - quiet < 150:
        text = open(f).read().split("\n") if os.path.exists(f) else []
        for l in text[seen:]: print(l, flush=True); quiet = time.time()
        for l in text[seen:]: failed += l.startswith("FAIL")
        seen = len(text)
        if text and text[-1] == "done": break
        if time.time() - quiet > 30 and time.time() - sampled > 40:
            # Nothing for half a minute: note what the app is doing.
            sampled = time.time()
            subprocess.run(["bash", "-c", f"uptime; sample RiggyIPTV 2 -file {out}/stall-{int(sampled)}.txt >/dev/null 2>&1; ps -Ao pcpu,comm -r | head -6"])
        time.sleep(1)
    else: print("FAIL  the test stopped (crash?)"); failed += 1; shot(u, "stuck")
    subprocess.run(["bash", "-c", f"cp ~/Library/Logs/DiagnosticReports/RiggyIPTV*.ips {out}/ 2>/dev/null"])
    sh("xcrun", "simctl", "uninstall", u, ID); sh("xcrun", "simctl", "install", u, app)
    docs = os.path.join(sh("xcrun", "simctl", "get_app_container", u, ID, "data").strip(), "Documents")
BOX = "--box" in sys.argv   # only the Classic box pictures
def screens(u, docs, names, pre, *extra):
    if BOX and not pre.startswith(("box-", "ipadbox-")): return
    m = os.path.join(docs, "demo-ready")
    for n in names:
        sh("xcrun", "simctl", "terminate", u, ID, check=False)
        if os.path.exists(m): os.remove(m)
        sh("xcrun", "simctl", "launch", u, ID, "-demoServer", base, "-demoScreen", n, *extra)
        t = time.time()
        while not os.path.exists(m) and time.time() - t < 60: time.sleep(0.5)
        shot(u, pre + n + ("-tilt" if "-demoTilt" in extra else ""))
def fresh(u):
    sh("xcrun", "simctl", "uninstall", u, ID); sh("xcrun", "simctl", "install", u, app)
    return os.path.join(sh("xcrun", "simctl", "get_app_container", u, ID, "data").strip(), "Documents")
def opening(u, name, screen):
    """The opening, stopped at a few points: with nothing saved (full), then with everything saved (quick)."""
    for run, stops in (("full", (0.02, 0.3, 0.6, 0.9, 1.25, 1.6, 2.0)), ("quick", (0.4, 1.3))):
        for h in stops:
            docs = fresh(u) if run == "full" else os.path.join(sh("xcrun", "simctl", "get_app_container", u, ID, "data").strip(), "Documents")
            m = os.path.join(docs, "opening-held")
            if run == "quick":
                # One undisturbed start saves the lists.
                if h == stops[0]: sh("xcrun", "simctl", "launch", "--terminate-running-process", u, ID, "-demoServer", base, "-demoScreen", "home"); time.sleep(20)
                if os.path.exists(m): os.remove(m)
            sh("xcrun", "simctl", "launch", "--terminate-running-process", u, ID, "-demoServer", base, "-demoScreen", screen, "-openingHold", str(h))
            t = time.time()
            while not os.path.exists(m) and time.time() - t < 60: time.sleep(0.5)
            if not os.path.exists(m): print("no opening for", name, run, h)
            shot(u, f"{name}{run}-{h}")
sh("xcrun", "simctl", "launch", u, ID, "-demoServer", base, "-demoScreen", "home"); time.sleep(25)   # a first start is slow
if "--no-opening" not in sys.argv: opening(u, "opening-tall-", "opening"); opening(u, "opening-wide-", "opening-wide")
docs = fresh(u)
screens(u, docs, ["home-wide", "dock-wide", "live-wide", "movies-wide", "movie-wide", "guide-wide", "settings-wide"], "phone-")
screens(u, docs, ["home", "schedule", "recordings", "live", "guide", "catchup", "movies", "movie", "show", "mini", "series", "search", "settings", "playlists", "player"], "phone-")
screens(u, docs, ["home", "movie", "home-wide"], "phone-", "-demoTilt", "0.8")
screens(u, docs, ["home", "live", "dock", "categories", "keypad", "keypad-wide", "settings", "player", "home-wide", "live-wide", "dock-wide", "movies-wide"], "box-", "-demoLayout", "classic")
# Home and a film's page, filmed as they appear.
for n in () if BOX else ("home", "movie"):
    sh("xcrun", "simctl", "terminate", u, ID, check=False)
    p = subprocess.Popen(["xcrun", "simctl", "io", u, "recordVideo", "--codec", "h264", "--force", os.path.join(out, f"film-{n}.mp4")]); time.sleep(2)
    sh("xcrun", "simctl", "launch", u, ID, "-demoServer", base, "-demoScreen", n); time.sleep(16); p.send_signal(2); p.wait()
# The Classic box's row of pictures: at rest, then moving.
sh("xcrun", "simctl", "terminate", u, ID, check=False)
sh("xcrun", "simctl", "launch", u, ID, "-demoServer", base, "-demoScreen", "home", "-demoLayout", "classic", "-demoSwipe"); time.sleep(13)
p = subprocess.Popen(["xcrun", "simctl", "io", u, "recordVideo", "--codec", "h264", "--force", os.path.join(out, "film-row.mp4")]); time.sleep(26); p.send_signal(2); p.wait()
sh("xcrun", "simctl", "shutdown", u, check=False)
u, docs = boot(pick("iPad Pro", "13-inch"))
screens(u, docs, ["home", "live", "dock", "movies", "opening", "home-wide", "dock-wide"], "ipad-")
screens(u, docs, ["home", "dock", "home-wide", "dock-wide"], "ipadbox-", "-demoLayout", "classic")
print("failed:", failed); sys.exit(1 if failed else 0)
