#!/usr/bin/env python3
"""The new version put over older ones that were in use: the playlist, the favourites, what was watched and the settings have
to be there still, with and without a network. Usage: update_test.py OUT_DIR NEW.apk OLD.apk…"""
import os, re, subprocess, sys, time, urllib.request
import xml.etree.ElementTree as E

OUT, NEW, OLDS = sys.argv[1], sys.argv[2], sys.argv[3:]
PKG, SERVER = "com.riggyiptv.app", "http://10.0.2.2:8765"
os.makedirs(OUT, exist_ok=True)
bad = 0


def adb(*a, t=180):
    try: return subprocess.run(["adb", *a], capture_output=True, timeout=t).stdout
    except subprocess.TimeoutExpired: return b""


def sh(c): return adb("shell", c).decode("utf8", "replace").strip()
def say(*a): print(time.strftime("%H:%M:%S"), *a, flush=True); print(time.strftime("%H:%M:%S"), *a, file=open(OUT + "/update.txt", "a"))
def shot(n): open(f"{OUT}/{n}.png", "wb").write(adb("exec-out", "screencap -p"))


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
            if (t.strip() == text if exact else text in t) and b[2] > b[0] and b[3] > b[1]:
                sh(f"input tap {(b[0] + b[2]) // 2} {(b[1] + b[3]) // 2}"); return True
        time.sleep(1)
    say("      not there:", text); return False


def key(*k):
    for x in k: sh(f"input keyevent {x}"); time.sleep(.7)


def field(name, text):
    if not tap(name): return
    time.sleep(1.5); sh(f"input text '{text}'"); time.sleep(.8); sh("input keyevent 66"); time.sleep(1.2)


def start(): sh(f"am start -W -n {PKG}/.MainActivity")
def again(wait=12): sh(f"am force-stop {PKG}"); time.sleep(1); start(); time.sleep(wait)
def gone(): return not sh(f"pidof {PKG}")
def provider(q): urllib.request.urlopen("http://127.0.0.1:8765/_set?" + q, timeout=20).read()
def there(text): return any(text in t for t, _ in nodes())


def crashes():
    """What our app stopped at; other apps on an emulator stop now and then too."""
    out, on = [], False
    for l in adb("logcat", "-d", "-b", "crash").decode("utf8", "replace").splitlines():
        if "FATAL EXCEPTION" in l: on = False; head = l
        elif "Process: " in l: on = PKG in l; out += [head] if on else []
        if on: out.append(l)
    return "\n".join(out)


for old in OLDS:
    name = os.path.basename(old)[:-4]
    say(f"== {name} on Android {sh('getprop ro.build.version.release')}")
    provider("down=0")
    adb("uninstall", PKG); adb("logcat", "-b", "all", "-c")
    ok("it's installed", b"Success" in adb("install", "-r", old))
    # The keyboard isn't what this is about.
    for i in sh("ime list -s").split(): sh(f"ime disable {i}")
    start(); time.sleep(16); shot(f"{name}-1-first")
    # The remote is on the button for it, or it has one that can be touched.
    for way in (lambda: key(23), lambda: tap("Add Playlist", 1), lambda: tap("Add playlist", 1), lambda: tap("Add a playlist", 1)):
        way(); time.sleep(2.5)
        if there("Server address"): break
    field("Server address", SERVER); field("Username", "u"); field("Password", "p"); shot(f"{name}-2-form")
    tap("Sign in and save"); time.sleep(14); shot(f"{name}-3-in")
    # A channel is watched and kept.
    touch = tap("Riggy News 24", 2)
    if not touch: key(23); time.sleep(2); key(23)
    time.sleep(8); shot(f"{name}-4-channel"); key(82); time.sleep(1); shot(f"{name}-5-kept")
    # A film is begun: half a minute is what makes it one to go on with.
    again()
    if touch: tap("Movies", 3); time.sleep(4); shot(f"{name}-6-movies"); tap("The Last Signal", 3); time.sleep(3); tap("Play", 3, True)
    else: key(22); time.sleep(4); key(23); time.sleep(3); shot(f"{name}-6-movies"); key(23); time.sleep(3); key(23)
    time.sleep(45); shot(f"{name}-7-film"); key(4); time.sleep(1); key(4); time.sleep(2); shot(f"{name}-8-left")
    was = crashes()
    sh(f"am force-stop {PKG}"); adb("logcat", "-b", "all", "-c")

    ok("the new one goes over it", b"Success" in (r := adb("install", "-r", NEW)), sh(f"dumpsys package {PKG} | grep versionName") + " " + r.decode("utf8", "replace")[-200:].strip())
    start()
    for i in range(7): shot(f"{name}-new-{i}"); time.sleep(1)
    time.sleep(8); shot(f"{name}-new-home"); w = words()
    ok("the playlist is there", "channels" in w and "dd a playlist" not in w and "dd playlist" not in w, w[:300])
    key(21, 21, 21); time.sleep(1); shot(f"{name}-new-favourites"); w = words(); ok("so is what was kept", "Riggy News 24" in w, w[:300])
    key(22, 22, 22, 22); time.sleep(3); shot(f"{name}-new-movies"); key(19, 19); time.sleep(1); shot(f"{name}-new-begun"); w = words(); ok("and the film that was begun", "The Last Signal" in w, w[:300])
    key(20, 20, 23); time.sleep(4); shot(f"{name}-new-movies-in"); key(4); time.sleep(1)
    key(21); time.sleep(1); key(23); time.sleep(3); shot(f"{name}-new-live"); key(23); time.sleep(7); shot(f"{name}-new-plays"); key(4, 4); time.sleep(1)
    key(21); time.sleep(1); shot(f"{name}-new-settings"); key(20, 20, 20, 20, 23); time.sleep(3); shot(f"{name}-new-all-settings"); key(4); time.sleep(1)
    ok("it's still running", not gone())
    # And with nothing but what was saved.
    provider("down=1"); again(14); shot(f"{name}-offline-home"); w = words()
    ok("while the provider is down it opens with what was saved", "channels" in w and "dd a playlist" not in w, w[:300])
    key(23); time.sleep(3); shot(f"{name}-offline-live"); provider("down=0")
    c = crashes(); ok("nothing crashed", not c, c[:1500])
    if was: say("      the old one had crashed:", was[:600])
say(f"{bad} failed")
