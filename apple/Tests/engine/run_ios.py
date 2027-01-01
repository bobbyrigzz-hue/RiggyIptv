#!/usr/bin/env python3
"""Runs the app in the simulator: run_ios.py APP BASE_URL OUT_DIR SET [SET …] [--names home,live] [--ios 18] [--old OLD_APP]
What it prints goes to run.log; the pictures go to OUT_DIR.
Sets: test (the self test), damaged (only its part about damaged channels), downloads, lighter (a channel that comes in too slowly), following (the next episode of a series), hls (channels in pieces), simple (the Simple list look), away (another app is used meanwhile), closed (the app is ended in the middle of them), update (OLD_APP, the version that's in the App Store, is used for a while, and then the new one is installed over it), moved (it's opened on somebody's next phone), perf (a very large playlist), rows (only what the rows of the lists cost), phone (or a third of it: one, two, three), wide, ipad, box, list, ipadbox, ipadlist, ipadwide (pictures of every screen; box and list are the other two looks),
more (sizes, countries, a television), television (only that), remote (pictures of it), tv (a real one, as far as the simulator has them),
touch (a finger on the glass: taps, holds, swipes; touchfar: only its part far down in a list, touchmore: only a film and the menu), films (Home, a film's page and the Classic box's row, filmed), opening (the opening, stopped at a few points),
big (pictures with a very large, untidy playlist), small (the screens with most on them, on the smallest phone)."""
import concurrent.futures, json, os, re, subprocess, sys, time, urllib.request
app, base, out = sys.argv[1:4]
args = sys.argv[4:]
# The newest iOS that this Mac has, or the newest of an older kind.
OLD = args.pop(args.index("--ios") + 1) if "--ios" in args else ""
BEFORE = args.pop(args.index("--old") + 1) if "--old" in args else ""
NAMES = set(args[args.index("--names") + 1].split(",")) if "--names" in args else None
SETS = [a for a in args if not a.startswith("--") and (not NAMES or a != args[args.index("--names") + 1])]
os.makedirs(out, exist_ok=True)
ID = "com.riggyiptv.app"
def sh(*a, check=True):
    r = subprocess.run(a, capture_output=True, text=True)
    if check and r.returncode: print(a, r.stderr); sys.exit(1)
    return r.stdout
types = json.loads(sh("xcrun", "simctl", "list", "devicetypes", "-j"))["devicetypes"]
rts = [r for r in json.loads(sh("xcrun", "simctl", "list", "runtimes", "-j"))["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
rt = sorted([r for r in rts if not OLD or r["version"].split(".")[0] == OLD], key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
ok = {d["identifier"] for d in rt.get("supportedDeviceTypes", [])}
def pick(*w): return [t for t in types if t["identifier"] in ok and all(x in t["name"] for x in w)][-1]
def newest(*names):
    """The first of these that this Mac has."""
    for n in names:
        for t in types:
            if t["name"] == n and t["identifier"] in ok: return t
    return pick("iPhone", "Pro Max")
print(rt["name"], SETS, NAMES or "")
def container(u): return os.path.join(sh("xcrun", "simctl", "get_app_container", u, ID, "data").strip(), "Documents")
def boot(dt):
    print(dt["name"], flush=True)
    # One that isn't ready after a while never will be: it's put away, and another one is made.
    for n in range(4):
        u = sh("xcrun", "simctl", "create", "riggy", dt["identifier"], rt["identifier"]).strip()
        try:
            subprocess.run(["xcrun", "simctl", "boot", u], timeout=300); subprocess.run(["xcrun", "simctl", "bootstatus", u, "-b"], capture_output=True, timeout=900); break
        except subprocess.TimeoutExpired:
            print("the phone doesn't start", flush=True); busy()
            try: subprocess.run(["xcrun", "simctl", "shutdown", u], timeout=120)
            except subprocess.TimeoutExpired: subprocess.run(["sudo", "-n", "killall", "-9", "com.apple.CoreSimulator.CoreSimulatorService"])
    sh("xcrun", "simctl", "status_bar", u, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100", check=False)
    sh("xcrun", "simctl", "install", u, app)
    quieten(u)
    return u
# What a new phone does for itself in its first hour, and what nobody here needs: looking through photos, learning about its owner, Siri, health.
# (And the Mac itself needn't look through its disk.)
subprocess.run(["sudo", "-n", "mdutil", "-a", "-i", "off"], capture_output=True)
NOISE = re.compile(r"mediaanalysis|photoanalysis|spotlightknowledge|corespotlight|searchd|intelligence|knowledgeconstruction|generativeexperience|modelcatalog|modelmanager|milod|assistantd|siri|suggest|proactive|duetexpert|contextstore|health|managedappdistribution|geoanalytics|gamed|chronod|newsd|weatherd|tipsd|homed|parsecd|biomesyncd|translation|naturallanguage|triald|aned|ScreenTime|familycircle|icloud|cloudd|bookassetd|podcast|itunescloud|remindd|calaccess|contactsd|financed|passd|wallet|findmy|searchparty|transparency", re.I)
def quieten(u):
    try: l = subprocess.run(["xcrun", "simctl", "spawn", u, "launchctl", "list"], capture_output=True, text=True, timeout=60).stdout.split("\n")
    except subprocess.TimeoutExpired: return print("its programs can't be listed", flush=True)
    names = [x.split("\t")[2] for x in l if x.count("\t") == 2 and NOISE.search(x.split("\t")[2]) and "UIKitApplication" not in x]
    t = time.time()
    def away(n):
        # Each of them takes seconds while the Mac is busy; many at a time, and not for ever.
        if time.time() - t > 150: return 0
        try: return int(subprocess.run(["xcrun", "simctl", "spawn", u, "launchctl", "remove", n], capture_output=True, timeout=60).returncode == 0)
        except subprocess.TimeoutExpired: return 0
    with concurrent.futures.ThreadPoolExecutor(12) as pool: gone = sum(pool.map(away, names))
    print("of", len(l), "programs", gone, "were sent away in", round(time.time() - t), "s", flush=True)
def busy():
    """How much the Mac has to do, and who's to blame."""
    r = subprocess.run(["ps", "-Ao", "pcpu,comm", "-r"], capture_output=True, text=True).stdout.split("\n")[1:15]
    print("load", " ".join(str(round(x)) for x in os.getloadavg()), "|", ", ".join(f"{x.split()[0]} {x.split('/')[-1][:28]}" for x in r if len(x.split()) > 1), flush=True)
    return next((float(x.split()[0]) for x in r if x.endswith("/RiggyIPTV")), 0)
spent = 0
def spends():
    """The app has a lot to do, and there's nothing to be seen of it: where it spends its time (spends-N.txt)."""
    global spent
    spent += 1; pid = subprocess.run(["pgrep", "-x", "RiggyIPTV"], capture_output=True, text=True).stdout.split()
    if spent > 6 or not pid: return
    try: subprocess.run(["sample", pid[0], "2", "-mayDie", "-file", f"{out}/spends-{spent}.txt"], capture_output=True, timeout=120)
    except subprocess.TimeoutExpired: print("it can't be looked at", flush=True)
def calm(most):
    """A simulated phone that has just been made is busy with itself for a while, and everything else on the Mac waits."""
    t = time.time(); told = t
    while os.getloadavg()[0] > 30 and time.time() - t < most:
        time.sleep(5)
        if time.time() - told > 90: told = time.time(); busy()
    print("calm after", round(time.time() - t), "s, load", round(os.getloadavg()[0]), flush=True)
def shot(u, name):
    try: subprocess.run(["xcrun", "simctl", "io", u, "screenshot", os.path.join(out, name + ".png")], capture_output=True, timeout=120)
    except subprocess.TimeoutExpired: print("no picture of", name, flush=True)
def launch(u, *a):
    # Now and then a simulated phone doesn't answer any more. It's tried again then, instead of waiting for as long as the job may take.
    for _ in range(4):
        try: r = subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", u, ID, *a], capture_output=True, text=True, timeout=150)
        except subprocess.TimeoutExpired: print("the phone doesn't answer", flush=True); busy(); continue
        if r.returncode == 0: return r.stdout
        print("launch", r.returncode, r.stderr.strip()[-300:], flush=True); time.sleep(5)
    print("FAIL  the app can't be started", flush=True); sys.exit(1)
def warm(u):
    """A first start is slow."""
    launch(u, "-demoServer", base, "-demoScreen", "home"); time.sleep(25); calm(240)
def fresh(u):
    sh("xcrun", "simctl", "uninstall", u, ID); sh("xcrun", "simctl", "install", u, app)
def running(): return subprocess.run(["pgrep", "-x", "RiggyIPTV"], capture_output=True).returncode == 0
told = set()
def ended(u):
    """Why iOS ended the app, as far as it says so."""
    try: r = subprocess.run(["xcrun", "simctl", "spawn", u, "log", "show", "--style", "compact", "--last", "3m", "--predicate", '(process == "runningboardd" OR process == "SpringBoard") AND eventMessage CONTAINS "riggyiptv" AND (eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "exit" OR eventMessage CONTAINS[c] "kill" OR eventMessage CONTAINS[c] "watchdog" OR eventMessage CONTAINS[c] "expir")'], capture_output=True, text=True, timeout=120).stdout.split("\n")
    except subprocess.TimeoutExpired: r = ["(its log can't be read)"]
    for l in r[-25:]: print("   ", l[11:420], flush=True)
def rounds(u):
    """What UIKit says about a layout that went round in circles."""
    f = os.path.join(out, "app.err")
    if os.path.exists(f): print("\n".join("    " + l[:600] for l in open(f, errors="replace").read().split("\n")[-60:]), flush=True)
    try: r = subprocess.run(["xcrun", "simctl", "spawn", u, "log", "show", "--style", "compact", "--last", "5m", "--predicate", 'category == "LayoutLoop"'], capture_output=True, text=True, timeout=200).stdout.split("\n")
    except subprocess.TimeoutExpired: r = ["(its log can't be read)"]
    open(os.path.join(out, "loop.txt"), "w").write("\n".join(r)); print("    a layout in circles:", len(r), "lines in loop.txt", flush=True)
def crashes():
    """Copies new crash logs and prints where the app stopped."""
    time.sleep(4)
    d = os.path.expanduser("~/Library/Logs/DiagnosticReports")
    for f in sorted(os.listdir(d)) if os.path.isdir(d) else []:
        if not f.startswith("RiggyIPTV") or not f.endswith(".ips") or f in told: continue
        told.add(f); text = open(os.path.join(d, f)).read(); open(os.path.join(out, f), "w").write(text)
        try:
            j = json.loads(text.split("\n", 1)[1]); im = j["usedImages"]
            print("CRASH", f, j.get("exception", {}).get("type"), j.get("exception", {}).get("subtype", ""), json.dumps(j.get("asi"))[:500], flush=True)
            for x in (j.get("lastExceptionBacktrace") or [])[:30] + [{}] + j["threads"][j["faultingThread"]]["frames"][:30]:
                print("   ", im[x["imageIndex"]].get("name", "?"), x.get("symbol", "?")[:160], "+", x.get("symbolLocation", 0), x.get("sourceFile", ""), x.get("sourceLine", "")) if x else print("    --")
        except Exception as e: print("CRASH", f, "(can't be read)", e)
def screens(u, names, pre, *extra):
    """One start of the app shows all of them; it waits for each picture to be taken before going on."""
    docs = container(u); ready, go = os.path.join(docs, "demo-ready"), os.path.join(docs, "demo-next")
    left = [n for n in names if not NAMES or n.replace("-wide", "") in NAMES]; tries = 0
    while left and tries < 4:
        sh("xcrun", "simctl", "terminate", u, ID, check=False)
        for f in (ready, go):
            if os.path.exists(f): os.remove(f)
        # A list of one is taken for a single screen; the extra one is never waited for.
        launch(u, "-demoServer", base, "-demoScreens", ",".join(left + ["home"]), *extra)
        while left:
            n = left[0]; t = time.time()
            seen = time.time(); gone = False
            while time.time() - t < 100 and not gone and not (os.path.exists(ready) and open(ready).read() == n):
                time.sleep(0.2)
                if time.time() - seen > 3: seen = time.time(); gone = not running()
            late = gone or time.time() - t >= 100
            shot(u, pre + n); print(pre + n, round(time.time() - t, 1), "s", "GONE" if gone else "LATE" if late else "", flush=True)
            left.pop(0)
            if late: tries += 1; crashes(); break
            open(go, "w").close()
            while os.path.exists(go) and time.time() - t < 130: time.sleep(0.1)
def rotate():
    """Turns the simulated device a quarter to the left. An iPad can't be turned from inside the app."""
    subprocess.run(["open", "-a", "Simulator"]); time.sleep(12)
    r = subprocess.run(["osascript", "-e", 'tell application "Simulator" to activate', "-e", "delay 2", "-e", 'tell application "System Events" to key code 123 using command down'], capture_output=True, text=True, timeout=60)
    print("turned", r.returncode, r.stderr.strip(), flush=True); time.sleep(5)
def windows():
    """Whether there's a program that shows the simulated devices. (With Xcode 27 that's another one, DeviceHub, and it isn't needed: see `television`.)"""
    if subprocess.run(["open", "-a", "Simulator"], capture_output=True).returncode: return False
    time.sleep(8); return True
def television(u, on=True):
    """A television on the simulated phone's line: Simulator's menu "I/O", "External Displays", or simctl from Xcode 27 on. Whether that worked."""
    if not windows():
        def io(*a): r = subprocess.run(["xcrun", "simctl", "io", u, *a], capture_output=True, text=True, timeout=90); return r.returncode, (r.stdout + r.stderr).strip()
        if on and not hasattr(television, "told"): television.told = 1; print("screens:", io("enumerate")[1][:6000], flush=True)
        c, said = io("screenConfig", "--display=external", "power", "on" if on else "off"); print("television", "on" if on else "off", c, said[-300:], flush=True); time.sleep(6)
        if on: print("its size", *io("screenConfig", "--display=external", "geometry", "1920x1080"), flush=True); time.sleep(4)
        return c == 0
    menu = 'menu 1 of menu item "External Displays" of menu 1 of menu bar item "I/O" of menu bar 1'
    def ask(what): return subprocess.run(["osascript", "-e", 'tell application "Simulator" to activate', "-e", "delay 1", "-e", f'tell application "System Events" to tell process "Simulator" to {what}'], capture_output=True, text=True, timeout=90)
    r = ask(f"get name of every menu item of {menu}"); names = [n.strip() for n in r.stdout.split(",")]
    print("external displays:", r.stdout.strip() or r.stderr.strip(), flush=True)
    if len(names) < 2:
        r = ask('get name of every menu item of menu 1 of menu bar item "I/O" of menu bar 1'); print("I/O:", r.stdout.strip() or r.stderr.strip(), flush=True)
        return False
    want = next((n for n in names if "1080p" in n), names[-1]) if on else names[0]
    r = ask(f'click menu item "{want}" of {menu}'); print("chosen", want, r.returncode, r.stderr.strip(), flush=True); time.sleep(6)
    return r.returncode == 0
def outside(u, name):
    """What's on that television."""
    f = os.path.join(out, name + ".png")
    for t in (100, 200):
        try:
            r = subprocess.run(["xcrun", "simctl", "io", u, "screenshot", "--display=external", f], capture_output=True, text=True, timeout=t)
            print("television", name, "ok" if r.returncode == 0 else r.stderr.strip()[-200:], flush=True); return
        except subprocess.TimeoutExpired: print("television", name, "isn't there after", t, "s", flush=True)
def onTv(u):
    """The app with a television beside the phone."""
    warm(u); fresh(u)
    if not television(u): return 1
    def scenes():
        f = os.path.join(container(u), "scenes.txt"); print(open(f).read() if os.path.exists(f) else "nothing is said about its screens", flush=True)
    # (The simulated television never shows the phone itself: it stays black with nothing on it.)
    def go(name, screen, wait, *more):
        launch(u, "-demoServer", base, "-demoScreen", screen, *more); time.sleep(wait); shot(u, name); outside(u, name + "-tv"); print("==", name, flush=True); scenes()
    go("tv-2-home", "home", 35); go("tv-3-player", "playerup", 40); time.sleep(5); outside(u, "tv-3-player-tv-later")
    # Switched off and on again while it plays.
    television(u, False); time.sleep(3); shot(u, "tv-4-without"); television(u); time.sleep(3); shot(u, "tv-5-again"); outside(u, "tv-5-again-tv")
    go("tv-6-film", "tvpaused", 50); go("tv-7-mini", "mini", 45)
    print("it's", "there" if running() else "NOT there", flush=True); crashes()
    bad = written(u, "-selfTest", "selftest.txt", "-testOnly", "television", "-realTv", "1", go=lambda n=[]: (n.append(1), shot(u, f"tv-8-{len(n)}"), outside(u, f"tv-8-{len(n)}-tv")))
    television(u, False)
    return bad
def film(u, name, secs, wait, *a):
    sh("xcrun", "simctl", "terminate", u, ID, check=False)
    if wait: launch(u, *a); time.sleep(wait)
    p = subprocess.Popen(["xcrun", "simctl", "io", u, "recordVideo", "--codec", "h264", "--force", os.path.join(out, name + ".mp4")]); time.sleep(2)
    if not wait: launch(u, *a)
    time.sleep(secs); p.send_signal(2); p.wait()
def leaking(name):
    """What the app holds on to that it can't reach any more: two things that hold each other, mostly. By Apple's own means."""
    pid = subprocess.run(["pgrep", "-x", "RiggyIPTV"], capture_output=True, text=True).stdout.split()
    if not pid: return
    for tool in ("leaks", "heap"):
        try: t = subprocess.run([tool, *(["-groupByType"] if tool == "leaks" else ["-sumObjectFields"]), pid[0]], capture_output=True, text=True, timeout=240)
        except subprocess.TimeoutExpired: print(tool, "never comes to an end", flush=True); continue
        open(f"{out}/{tool}-{name}.txt", "w").write((t.stdout + t.stderr)[:600_000])
        for l in t.stdout.split("\n"):
            if "leaks for" in l or "leaks: " in l: print("     ", l.strip()[:200], flush=True)
def written(u, flag, file, *more, wait=480, keep=False, go=None):
    """Starts one of the app's own tests and prints what it writes, as it goes. Returns how many parts failed."""
    calm(wait)
    f = os.path.join(container(u), file)
    if os.path.exists(f): os.remove(f)
    # (A page that's laid out again and again, hundreds of times at once, never comes to an end: UIKit stops the app then and says which one.)
    sh("xcrun", "simctl", "launch", "--terminate-running-process", "--stdout=" + os.path.join(out, "app.log"), "--stderr=" + os.path.join(out, "app.err"), u, ID, flag, base, *more, *([] if "lists" in more else ["-UIViewLayoutFeedbackLoopDebuggingThreshold", "500"]))
    seen = 0; quiet = began = time.time(); sampled = 0; failed = 0
    while True:
        text = open(f).read().split("\n") if os.path.exists(f) else []
        for l in text[seen:]:
            print(l, flush=True); quiet = time.time(); failed += l.startswith("FAIL")
            if l == "GO" and go: go(); quiet = time.time()
        seen = len(text); turn = time.time()
        if text and text[-1] == "done": break
        if time.time() - quiet > 150: print("FAIL  the test stopped", flush=True); failed += 1; shot(u, "stuck"); crashes(); break
        if time.time() - began > 20 and not running(): print("FAIL  the app stopped", flush=True); failed += 1; shot(u, "stuck"); crashes(); ended(u); rounds(u); break
        if time.time() - quiet > 30 and time.time() - sampled > 40:
            # Nothing for half a minute: how busy the Mac is. (What the app is doing it writes down itself, see Whereabouts in SelfTest.swift.)
            sampled = time.time()
            if busy() > 80: spends()
        # Looking can take minutes on a busy Mac; that's not the app's fault.
        quiet += time.time() - turn
        time.sleep(1)
    subprocess.run(["bash", "-c", f"cp '{os.path.dirname(f)}/ffmpeg.log' {out}/ffmpeg.txt 2>/dev/null; cp '{os.path.dirname(f)}/threads.txt' {out}/threads-{int(began)}.txt 2>/dev/null; df -h /tmp | tail -1"])
    if "leaves" in more or any(str(m).startswith("anything") for m in more): leaking(str(more[1]).strip())
    if not keep: fresh(u)
    return failed
def addressed():
    """A playlist that's got from an address: five of the provider's channels."""
    os.makedirs("/tmp/media/art", exist_ok=True)
    open("/tmp/media/art/list.m3u", "w").write("#EXTM3U\n" + "".join(f'#EXTINF:-1 tvg-id="ch{i}" tvg-logo="{base}/art/channel-{i}.png" group-title="Mine",My channel {i}\n{base}/live/u/p/{i}.ts\n' for i in range(1, 6)))
def pictures(u, name):
    """One whenever the test asks for it."""
    n = []
    def go(): n.append(1); shot(u, f"{name}-{len(n)}")
    return go
def idle(most, still):
    """Waits until the provider has had nothing to do for so long."""
    t = last = time.time()
    while time.time() - t < most and time.time() - last < still:
        s = json.loads(urllib.request.urlopen(base + "/_stats").read())
        if s["active"]: last = time.time()
        time.sleep(1)
    print("the provider sent", s["films"] // 1000000, "MB, at most", s["most"], "at a time, refused", s["refused"], "after", round(last - t), "s; the app is", "there" if running() else "not there", flush=True)
def diary(u):
    d = os.path.join(container(u), "downloads.txt")
    print(open(d).read() if os.path.exists(d) else "no diary", flush=True)
    # And what iOS's own downloader has to say.
    try: r = subprocess.run(["xcrun", "simctl", "spawn", u, "log", "show", "--style", "compact", "--last", "6m", "--predicate", 'process == "nsurlsessiond" AND eventMessage CONTAINS "riggyiptv"'], capture_output=True, text=True, timeout=120).stdout.split("\n")
    except subprocess.TimeoutExpired: r = ["(its log can't be read)"]
    last = ""
    for l in [re.sub(r"<[0-9A-F-]{36}>", "", re.sub(r" (Df|E|I|Db|F) .*?background\]", "", l)) for l in r if l.startswith("20")][:140]:
        if l[24:] != last: print("   ", l[11:290], flush=True)
        last = l[24:]
def away(u):
    """Another app is opened while ours has three films to save, and then ours again."""
    urllib.request.urlopen(base + "/_reset").read()
    def other():
        sh("xcrun", "simctl", "launch", u, "com.apple.Preferences", check=False); time.sleep(3); shot(u, "away-1"); idle(320, 25); shot(u, "away-2")
        sh("xcrun", "simctl", "launch", u, ID, check=False)
    bad = written(u, "-selfTest", "selftest.txt", "-testOnly", "away", "-continued", "1", keep=True, go=other)
    diary(u); fresh(u)
    return bad
def closed(u):
    """The app is ended while iOS goes on with its downloads, and opened again when they're there."""
    urllib.request.urlopen(base + "/_reset").read()
    bad = written(u, "-selfTest", "selftest.txt", "-testOnly", "leaving", keep=True)
    sh("xcrun", "simctl", "terminate", u, ID, check=False); print("ended", round(time.time() % 1000, 2), flush=True)
    idle(240, 12)
    bad += written(u, "-selfTest", "selftest.txt", "-testOnly", "returning", wait=20, keep=True)
    diary(u); fresh(u)
    return bad
def lost(old, new, at=""):
    """What the old one had and the new one doesn't."""
    if isinstance(old, dict): return [x for k, v in old.items() for x in (lost(v, new[k], f"{at}/{k}") if isinstance(new, dict) and k in new else [f"{at}/{k} is gone"])]
    if isinstance(old, list):
        if len(old) != len(new): return [f"{at}: {len(old)} before, {len(new)} now"]
        return [x for i, (a, b) in enumerate(zip(old, new)) for x in lost(a, b, f"{at}/{i}")]
    return [] if old == new else [f"{at}: {str(old)[:80]!r} before, {str(new)[:80]!r} now"]
def update(u):
    """The version from the App Store is filled as its users did (Tests/update), the new one is installed over it, and everything has to be there."""
    urllib.request.urlopen(base + "/_reset").read()
    # (It's fetched by the app from the pretend provider.)
    os.makedirs("/tmp/media/art", exist_ok=True)
    addressed()
    # Once with a download that goes on while nobody looks; and once with one that had made way for something else while another waits, and
    # with a provider that doesn't answer when the new one is opened for the first time.
    bad = updated(u, "running")
    if not open(os.path.join(out, "version-old.txt")).read().startswith("1."): bad += updated(u, "held")
    fresh(u)
    return bad
def moved(u):
    """Somebody's next phone: what was saved came with the backup, and the key to it comes by iCloud, at once or later."""
    bad = 0
    for how in ("now", "late"):
        fresh(u); sh("xcrun", "simctl", "keychain", u, "reset", check=False); print("=== the key comes", how, flush=True)
        bad += written(u, "-selfTest", "selftest.txt", "-testOnly", "filled", wait=60, keep=True)
        a = json.load(open(os.path.join(container(u), "kept-old.json")))
        bad += written(u, "-selfTest", "selftest.txt", "-testOnly", "moved", "-nextPhone", how, wait=20, keep=True, go=pictures(u, f"moved-{how}"))
        f = os.path.join(container(u), "kept-new.json"); b = json.load(open(f)) if os.path.exists(f) else {}
        for x in (a, b):
            for p in x.get("playlists", []): p.pop("expiresAt", None)
        gone = lost(a, b); bad += len(gone)
        for l in gone: print("FAIL  lost:", l, flush=True)
        print("everything is the same:" if not gone else "of what there was:", {k: len(v) if isinstance(v, (list, dict)) else v for k, v in a.items() if k != "phone"}, flush=True)
        # And from then on by itself.
        launch(u); time.sleep(14); shot(u, f"moved-{how}-again")
    fresh(u)
    return bad
def updated(u, ends):
    sh("xcrun", "simctl", "uninstall", u, ID); sh("xcrun", "simctl", "install", u, BEFORE)
    plist = os.path.join(BEFORE, "Info.plist"); version = sh("/usr/libexec/PlistBuddy", "-c", "Print CFBundleShortVersionString", plist).strip()
    open(os.path.join(out, "version-old.txt"), "w").write(version)
    print(f"=== from {version}, a download is {ends}", flush=True); tag = "" if ends == "running" else ends + "-"
    bad = written(u, "-seed", "seed.txt", "-ends", ends, keep=True)
    shot(u, f"update-{tag}1-before")
    a = json.load(open(os.path.join(container(u), "kept-old.json"))); begun = a.pop("begun")
    sh("xcrun", "simctl", "terminate", u, ID, check=False); more = []
    if ends == "running":
        # As its users see it, without anything that belongs to a test: the version before, and then the new one's first start and its second.
        launch(u); time.sleep(12); shot(u, "update-2-before"); sh("xcrun", "simctl", "terminate", u, ID, check=False)
        sh("xcrun", "simctl", "install", u, app); print("the new one is installed over it", flush=True)
        launch(u)
        for i, s in enumerate((1.5, 1.5, 2, 3, 8)): time.sleep(s); shot(u, f"update-3-after-{i}")
        print("it's", "there" if running() else "NOT there", flush=True); bad += not running(); crashes()
        sh("xcrun", "simctl", "terminate", u, ID, check=False); time.sleep(2)
        launch(u); time.sleep(10); shot(u, "update-4-again"); sh("xcrun", "simctl", "terminate", u, ID, check=False)
    else:
        sh("xcrun", "simctl", "install", u, app); print("the new one is installed over it", flush=True)
        urllib.request.urlopen(base + "/_set?down=1").read(); more = ["-provider", "down"]
    bad += written(u, "-selfTest", "selftest.txt", "-testOnly", "updated", "-begun", str(begun), *more, wait=20, keep=True)
    urllib.request.urlopen(base + "/_set?down=0&dated=0").read()
    f = os.path.join(container(u), "kept-new.json")
    b = json.load(open(f)) if os.path.exists(f) else {}
    # (Its parts come in any order. And the pretend provider's subscription always ends ninety days from now.)
    b.pop("begun", 0)
    for x in (a, b):
        if x.get("phone"): x["phone"] = json.loads(x["phone"])
        for p in x.get("playlists", []): p.pop("expiresAt", None)
        # (Ours is the player again for those who chose another one before 2.2, see Seed.swift.)
        if x.get("settings", {}).pop("playerEngine", "riggy") != ("standard" if x is a and version < "2.2" else "riggy"): print("FAIL  the player", flush=True); bad += 1
    gone = lost(a, b)
    for l in gone: print("FAIL  lost:", l, flush=True)
    print("everything that was kept is the same:" if not gone else "of what was kept:", {k: len(v) if isinstance(v, (list, dict)) else v for k, v in a.items() if k != "phone"}, flush=True)
    for n, x in (("kept-old", a), ("kept-new", b)): json.dump(x, open(os.path.join(out, f"{n}-{ends}.txt"), "w"), indent=1, sort_keys=True)
    diary(u)
    return bad + len(gone)
def touch(u, keys=(), who=""):
    """A finger on the glass, or keys on a keyboard, by Apple's own means (see Tests/touch)."""
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "touch"); d = "/tmp/touch"
    subprocess.run(["rm", "-rf", d]); subprocess.run(["cp", "-R", here, d], check=True)
    gen = os.path.expanduser("~/tools/xcodegen/bin/xcodegen")
    if not os.path.exists(gen):
        os.makedirs(os.path.expanduser("~/tools"), exist_ok=True)
        for _ in range(3):
            if subprocess.run(["gh", "release", "download", "2.44.1", "-R", "yonaskolb/XcodeGen", "-p", "xcodegen.zip", "-D", "/tmp", "--clobber"], timeout=180).returncode == 0: break
        subprocess.run(["unzip", "-qo", "/tmp/xcodegen.zip", "-d", os.path.expanduser("~/tools")], check=True)
    print(sh(gen, "generate", "--spec", d + "/project.yml").strip()[-200:], flush=True)
    f = os.path.join(out, "touch.txt"); failed = 0
    env = dict(os.environ, TEST_RUNNER_BASE=base, TEST_RUNNER_OUT=out, TEST_RUNNER_WHO=who)
    for big, tests in ((0, keys),) if keys else ((0, ["testSimpleList", "testListWays", "testFilm", "testMenu"] if "touch" in SETS else ["testFilm", "testMenu"] if "touchmore" in SETS else []), (1, ["testFarSimple", "testFarModern", "testFarClassic"] if set(SETS) & {"touch", "touchfar"} else [])):
        if not tests: continue
        urllib.request.urlopen(base + f"/_set?big={big}").read(); fresh(u); calm(240)
        for t in tests:
            before = open(f).read() if os.path.exists(f) else ""
            try: r = subprocess.run(["xcodebuild", "test", "-project", d + "/Touch.xcodeproj", "-scheme", "Touch", "-destination", "id=" + u, "-derivedDataPath", "/tmp/touchdd", "-only-testing:Touch/Touch/" + t], capture_output=True, text=True, env=env, timeout=1500); said = r.stdout + r.stderr
            except subprocess.TimeoutExpired as e: said = "too slow " + str(e.stdout or b"")[-3000:]
            new = (open(f).read() if os.path.exists(f) else "")[len(before):].strip()
            print(new or "FAIL  " + t + " said nothing", flush=True)
            failed += len(re.findall(r"^FAIL", new, re.M)) + (not new)
            if not new or "FAIL" in new or "TEST FAILED" in said: print("\n".join([l for l in said.split("\n") if "error" in l or "Test Case" in l][-30:]), flush=True)
    urllib.request.urlopen(base + "/_set?big=0").read(); fresh(u)
    return failed
def opening(u, name, screen):
    """The opening, stopped at a few points: with nothing saved (full), then with everything saved (quick)."""
    for run, stops in (("full", (0.02, 0.3, 0.6, 0.9, 1.25, 1.6, 2.0)), ("quick", (0.4, 1.3))):
        for h in stops:
            if run == "full": fresh(u)
            m = os.path.join(container(u), "opening-held")
            if run == "quick":
                # One undisturbed start saves the lists.
                if h == stops[0]: launch(u, "-demoServer", base, "-demoScreen", "home"); time.sleep(20)
                if os.path.exists(m): os.remove(m)
            launch(u, "-demoServer", base, "-demoScreen", screen, "-openingHold", str(h))
            t = time.time()
            while not os.path.exists(m) and time.time() - t < 60: time.sleep(0.5)
            if not os.path.exists(m): print("no opening for", name, run, h)
            shot(u, f"{name}{run}-{h}")

UPRIGHT = ["home", "home2", "tonight", "tonightcard", "live", "dock", "guide", "card", "catchup", "movies", "movie", "movie2", "moviechoice", "show", "schedule", "recordings", "mini", "series", "search", "searching", "found", "favourites", "sorting", "recent", "homeoffline", "downloads", "downloadsopen", "settings", "settings2", "playlists", "offers", "addplaylist", "vpn", "player", "playerup", "slow", "filmplayer", "error", "channels", "details", "lips", "checkup", "checkupslow", "checkupfine", "cats", "licences", "news", "settings3", "settings4", "sending", "scanning", "playlists2", "settings5", "next", "next2"]
SIDEWAYS = ["home-wide", "dock-wide", "live-wide", "slow-wide", "guide-wide", "movies-wide", "movie-wide", "show-wide", "search-wide", "settings-wide", "filmplayer-wide", "details-wide", "lips-wide", "sending-wide", "checkup-wide", "checkupslow-wide"]
LIST = ["home", "live", "dock", "insidedock", "stage", "inside", "movies", "films", "filmpage", "filmbelow", "look", "looknone", "lookchannels", "typing", "guide", "catchup", "favourites", "downloads", "search", "settings", "settings2", "playlists", "recordings", "mini", "stageerror", "player", "home-wide", "live-wide", "insidedock-wide", "films-wide", "player-wide"]
failed = 0
if any(s.startswith("anything") for s in SETS) or set(SETS) & {"test", "leaves", "damaged", "downloads", "lighter", "following", "hls", "simple", "looks", "more", "others", "asked", "tape", "television", "anything", "anything2", "anything3", "lists", "lists2", "remote", "tv", "keys", "back", "away", "closed", "update", "moved", "perf", "rows", "touch", "touchfar", "touchmore", "phone", "one", "two", "three", "wide", "box", "list", "films", "opening", "big", "small"}:
    # The tall screens on an ordinary phone, the rest on the largest.
    u = boot(newest("iPhone SE (3rd generation)", "iPhone 16e", "iPhone 17e") if "small" in SETS else newest("iPhone 17 Pro", "iPhone 16 Pro", "iPhone 17") if set(SETS) & {"phone", "one", "two", "three", "big", "list", "remote", "touch", "touchfar", "touchmore"} else newest("iPhone 17 Pro Max", "iPhone 16 Pro Max"))
    if "test" in SETS: failed += written(u, "-selfTest", "selftest.txt")
    addressed()
    for part in ("leaves", "damaged", "downloads", "lighter", "following", "hls", "simple", "looks", "more", "others", "asked", "tape", "television", "anything", "anything2", "anything3", "lists", "lists2", *[s for s in SETS if re.match(r"anything\d{4,}$", s)]):
        # ("anything1798766302820": once more with that seed. That one went round in circles until 2.3.0, see AppModel.hasChannelPage.)
        if part in SETS and re.match(r"anything\d{4,}$", part): failed += written(u, "-selfTest", "selftest.txt", "-testOnly", "anything", "-seed", part[8:], "-minutes", "3" if sum(s.startswith("anything") for s in SETS) == 1 else "0.5")
        elif part in SETS: seed = str(int(time.time() * 1000)); print("seed", seed); failed += written(u, "-selfTest", "selftest.txt", "-testOnly", part.rstrip("23") if part != "lists2" else "lists ", "-seed", seed, "-minutes", "12", go=pictures(u, part))
    if "tv" in SETS: failed += onTv(u)
    if "keys" in SETS: failed += touch(u, ["testKeyWays", "testKeys"])
    if "back" in SETS: failed += touch(u, ["testBack", "testListWays"])
    if "keys" in SETS: p = boot(pick("iPad Pro", "13-inch")); warm(p); fresh(p); failed += touch(p, ["testKeyWays", "testKeys"], "pad-")
    if "away" in SETS: failed += away(u)
    if "closed" in SETS: failed += closed(u)
    if "update" in SETS: failed += update(u)
    if "moved" in SETS: failed += moved(u)
    if set(SETS) & {"touch", "touchfar", "touchmore"}: failed += touch(u)
    if set(SETS) & {"perf", "rows", "big", "small"}:
        # The very large lists are written before anyone asks for them.
        q = "/player_api.php?username=u&password=p&action="
        for a in ("/_set?big=1", q + "get_live_streams", q + "get_vod_streams", q + "get_series", "/xmltv.php?username=u&password=p", "/_set?big=0"):
            t = time.time(); n = len(urllib.request.urlopen(base + a, timeout=300).read()); print(a.split("=")[-1], n // 1000, "KB", round(time.time() - t, 1), "s", flush=True)
    if "perf" in SETS: failed += written(u, "-perfTest", "perftest.txt")
    if "rows" in SETS: failed += written(u, "-perfTest", "perftest.txt", "-perfOnly", "rows")
    warm(u)
    if "big" in SETS:
        fresh(u); urllib.request.urlopen(base + "/_set?big=1&vip=1").read()
        screens(u, ["home", "home2", "live", "vip", "group", "dock", "guide", "card", "catchup", "movies", "look", "looknone", "series", "searching", "channels", "settings", "lands", "mylands", "catspin", "cats", "live-wide", "dock-wide", "look-wide", "vip-wide", "lands-wide"], "big-")
        screens(u, ["home", "live", "vip", "group", "dock", "categories", "movies", "look", "mylands", "player", "home-wide", "dock-wide"], "bigbox-", "-demoLayout", "classic")
        screens(u, ["home", "live", "dock", "insidedock", "inside", "lookchannels", "movies", "films", "look", "mylands", "dock-wide"], "biglist-", "-demoLayout", "list")
        fresh(u); urllib.request.urlopen(base + "/_set?big=0&vip=0").read()
    if "small" in SETS:
        fresh(u); urllib.request.urlopen(base + "/_set?big=1").read()
        screens(u, ["home", "home2", "live", "dock", "guide", "card", "catchup", "movies", "movie", "show", "search", "channels", "playerup", "error", "settings", "addplaylist", "live-wide", "dock-wide", "home-wide", "movie-wide"], "small-")
        screens(u, ["home", "live", "dock", "categories", "movies", "home-wide", "dock-wide"], "smallbox-", "-demoLayout", "classic")
        screens(u, ["home", "live", "dock", "insidedock", "stage", "typing", "films", "settings", "home-wide", "dock-wide"], "smalllist-", "-demoLayout", "list")
        fresh(u); urllib.request.urlopen(base + "/_set?big=0").read()
    if "phone" in SETS: screens(u, UPRIGHT, "phone-")
    # The same in three parts, to run side by side.
    for k, part in enumerate(("one", "two", "three")):
        if part in SETS: screens(u, UPRIGHT[k::3], "phone-")
    if set(SETS) & {"phone", "three"}: screens(u, ["welcome"], "phone-")
    if "wide" in SETS: screens(u, SIDEWAYS, "phone-")
    if "box" in SETS: screens(u, ["home", "live", "dock", "categories", "keypad", "movies", "settings", "player", "home-wide", "live-wide", "dock-wide", "keypad-wide", "movies-wide"], "box-", "-demoLayout", "classic")
    if "list" in SETS: screens(u, LIST, "list-", "-demoLayout", "list")
    if "remote" in SETS:
        # The phone while the picture is on a television, and what's on the television.
        screens(u, ["remote", "remotefilm", "remotedock", "remotemini", "tvhelp", "tvlive-wide", "tvfilm-wide", "remote-wide", "remotefilm-wide", "remotedock-wide"], "phone-")
        screens(u, ["remotestage", "remote"], "list-", "-demoLayout", "list")
        screens(u, ["remote", "remotedock-wide"], "box-", "-demoLayout", "classic")
    if "films" in SETS:
        film(u, "film-home", 16, 0, "-demoServer", base, "-demoScreen", "home")
        film(u, "film-movie", 16, 0, "-demoServer", base, "-demoScreen", "movie")
        film(u, "film-row", 26, 13, "-demoServer", base, "-demoScreen", "home", "-demoLayout", "classic", "-demoSwipe")
    if "opening" in SETS: opening(u, "opening-tall-", "opening"); opening(u, "opening-wide-", "opening-wide")
    sh("xcrun", "simctl", "shutdown", u, check=False)
if set(SETS) & {"ipad", "ipadbox", "ipadlist", "ipadwide"}:
    u = boot(pick("iPad Pro", "13-inch")); warm(u)
    if "ipad" in SETS: screens(u, ["home", "live", "dock", "guide", "movies", "movie", "show", "search", "settings", "playlists", "home2"], "ipad-")
    if "ipadbox" in SETS: screens(u, ["home", "live", "dock", "movies"], "ipadbox-", "-demoLayout", "classic")
    if "ipadlist" in SETS: screens(u, ["home", "live", "dock", "insidedock", "films", "settings"], "ipadlist-", "-demoLayout", "list")
    if "ipadwide" in SETS:
        rotate()
        screens(u, [n + "-wide" for n in ("home", "home2", "live", "dock", "guide", "movies", "movie", "show", "search", "player", "settings")], "ipad-")
        screens(u, ["home-wide", "live-wide", "dock-wide", "movies-wide"], "ipadbox-", "-demoLayout", "classic")
print("failed:", failed); sys.exit(1 if failed else 0)
