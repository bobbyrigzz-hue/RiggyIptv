#!/usr/bin/env python3
"""Takes the App Store screenshots on the iPhone and iPad simulators.

Usage: shoot.py APP_PATH BASE_URL OUT_DIR
"""
import json, os, subprocess, sys, time

app, base, out = sys.argv[1], sys.argv[2].rstrip("/"), sys.argv[3]
os.makedirs(out, exist_ok=True)
BUNDLE = "com.riggyiptv.app"
SCREENS = [("1-home", "home"), ("2-live", "live"), ("3-guide", "guide"), ("4-movies", "movies"),
           ("5-movie", "movie"), ("6-series", "show"), ("7-player", "player")]

def sh(*a, check=True):
    print("+", " ".join(a), flush=True)
    return subprocess.run(a, check=check, capture_output=True, text=True).stdout

types = json.loads(sh("xcrun", "simctl", "list", "devicetypes", "-j"))["devicetypes"]
runtimes = [r for r in json.loads(sh("xcrun", "simctl", "list", "runtimes", "-j"))["runtimes"]
            if r.get("platform") == "iOS" and r.get("isAvailable")]
runtime = sorted(runtimes, key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
supported = {d["identifier"] for d in runtime.get("supportedDeviceTypes", [])} or {t["identifier"] for t in types}
print("runtime", runtime["identifier"])

def pick(words, prefer=()):
    cands = [t for t in types if t["identifier"] in supported and all(w in t["name"] for w in words)]
    for p in prefer:
        for t in cands:
            if p in t["name"]:
                return t
    return cands[-1] if cands else None

# 6.9-inch iPhones (1320 x 2868): the size App Store Connect asks for first.
devices = [("iPhone-6.9", pick(["iPhone", "Pro Max"], ("iPhone 17 Pro Max", "iPhone 16 Pro Max"))),
           ("iPad-13", pick(["iPad Pro", "13-inch"]))]
args = ["-demoPlaylist", base + "/demo.m3u", "-demoEpg", base + "/guide.xml"]

for label, dt in devices:
    if not dt:
        print("no device type for", label); continue
    print("device", label, dt["name"], flush=True)
    udid = sh("xcrun", "simctl", "create", "shots-" + label, dt["identifier"], runtime["identifier"]).strip()
    sh("xcrun", "simctl", "boot", udid)
    sh("xcrun", "simctl", "bootstatus", udid, "-b")
    sh("xcrun", "simctl", "status_bar", udid, "override", "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active",
       "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4", "--batteryState", "charged", "--batteryLevel", "100", check=False)
    sh("xcrun", "simctl", "install", udid, app)
    data = sh("xcrun", "simctl", "get_app_container", udid, BUNDLE, "data").strip()
    marker = os.path.join(data, "Documents", "demo-ready")
    for name, screen in SCREENS:
        sh("xcrun", "simctl", "terminate", udid, BUNDLE, check=False)
        if os.path.exists(marker):
            os.remove(marker)
        sh("xcrun", "simctl", "launch", udid, BUNDLE, *args, "-demoScreen", screen)
        # The app writes the marker once the screen has loaded (the cloud Mac is slow, so no fixed wait).
        for _ in range(180):
            if os.path.exists(marker):
                break
            time.sleep(1)
        else:
            print("screen never reported ready:", screen, flush=True)
        time.sleep(2)
        path = os.path.join(out, f"{label}-{name}.png")
        sh("xcrun", "simctl", "io", udid, "screenshot", path)
        if label.startswith("iPhone") and screen == "player":
            # The simulator saves the screen upright; turn the sideways player picture the right way round.
            sh("sips", "-r", "270", path, check=False)
    sh("xcrun", "simctl", "shutdown", udid, check=False)
print("done")
