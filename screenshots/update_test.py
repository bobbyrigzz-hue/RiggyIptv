#!/usr/bin/env python3
"""The new version put over older ones that were in use: the playlist, the favourites, what was watched and the settings have
to be there still, with and without a network. Usage: update_test.py OUT_DIR NEW.apk OLD.apk…"""
import os, re, subprocess, sys, time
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
def gone(): return PKG not in sh("ps -A -o NAME") and PKG not in sh("ps | grep riggy")
def crashes(): return "\n".join(l for l in adb("logcat", "-d", "-b", "crash").decode("utf8", "replace").splitlines() if l.strip() and not l.startswith("---------"))


for old in OLDS:
    name = os.path.basename(old)[:-4]
    say(f"== {name} on Android {sh('getprop ro.build.version.release')}")
    adb("uninstall", PKG); adb("logcat", "-b", "all", "-c")
    ok("it's installed", b"Success" in adb("install", "-r", old))
    # The keyboard isn't what this is about.
    for i in sh("ime list -s").split(): sh(f"ime disable {i}")
    start(); time.sleep(14); shot(f"{name}-1-first")
    if not (tap("Add a playlist", 2) or tap("Add playlist", 4)): shot(f"{name}-lost"); say(words())
    time.sleep(2)
    if not any("Server address" in t for t, _ in nodes()): tap("Add playlist", 3); time.sleep(2)
    field("Server address", SERVER); field("Username", "u"); field("Password", "p"); shot(f"{name}-2-form")
    tap("Sign in and save"); time.sleep(12); shot(f"{name}-3-in")
    # A channel is watched and kept, and a film is begun.
    tap("Live TV", 3); time.sleep(3); shot(f"{name}-4-live"); key(20, 23); time.sleep(7); shot(f"{name}-5-channel"); key(82); time.sleep(1); shot(f"{name}-6-kept")
    key(4, 4); time.sleep(1); tap("Movies", 3); time.sleep(3); shot(f"{name}-7-movies"); key(20, 23); time.sleep(3); tap("Play", 3, True); time.sleep(12); shot(f"{name}-8-film"); key(4, 4, 4); time.sleep(1); shot(f"{name}-9-left")
    say("      saved:", sh(f"dumpsys package {PKG} | grep -E 'versionName|versionCode'").replace("\n", " "))
    was = crashes()
    sh(f"am force-stop {PKG}"); adb("logcat", "-b", "all", "-c")

    ok("the new one goes over it", b"Success" in adb("install", "-r", NEW), sh(f"dumpsys package {PKG} | grep versionName"))
    start()
    for i in range(7): shot(f"{name}-new-{i}"); time.sleep(1)
    time.sleep(6); shot(f"{name}-new-home"); w = words()
    ok("the playlist is there", "channel" in w and "Add a playlist" not in w and "Add playlist" not in w, w[:400])
    tap("Favourites", 3); time.sleep(2); shot(f"{name}-new-favourites"); key(23); time.sleep(2); shot(f"{name}-new-favourites-in"); key(4); time.sleep(1)
    tap("Live TV", 3); time.sleep(1); key(23); time.sleep(3); shot(f"{name}-new-live"); key(23); time.sleep(6); shot(f"{name}-new-plays"); key(4, 4); time.sleep(1)
    tap("Movies", 3); time.sleep(1); shot(f"{name}-new-movies"); key(23); time.sleep(3); shot(f"{name}-new-movies-in"); key(4); time.sleep(1)
    tap("Settings", 3); time.sleep(1); key(23); time.sleep(2); shot(f"{name}-new-settings"); key(4, 4)
    ok("it's still running", not gone())
    # And with nothing but what was saved.
    sh("svc wifi disable; svc data disable"); sh(f"am force-stop {PKG}"); time.sleep(3); start(); time.sleep(12); shot(f"{name}-offline-home"); w = words()
    ok("without a network it opens with what was saved", "channel" in w, w[:300])
    key(23); time.sleep(3); shot(f"{name}-offline-live"); sh("svc wifi enable; svc data enable"); time.sleep(8)
    c = crashes(); ok("nothing crashed", PKG not in c and "FATAL" not in c, c[:1500])
    if was: say("      the old one had crashed:", was[:600])
say(f"{bad} failed")
