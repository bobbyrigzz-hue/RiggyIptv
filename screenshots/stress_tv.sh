#!/usr/bin/env bash
# A playlist as large as real ones, a TV with little memory, and a channel that sends as much as 4K does:
# does it go on playing, and does the app survive? Usage: stress_tv.sh OUT_DIR
set -u
OUT=$1; mkdir -p "$OUT"
PKG=com.riggyiptv.app.debug; S=http://10.0.2.2:8765
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.7; done; }
mem() { adb shell dumpsys meminfo $PKG | awk -v n="$1" '/Java Heap:/{j=$3} /Native Heap:/{h=$3} /Graphics:/{g=$2} /TOTAL PSS:/{t=$3} /^ *TOTAL:/{if(!t)t=$2} END{printf "%-22s java %4d MB   native %4d MB   graphics %4d MB   all %4d MB\n", n, j/1024, h/1024, g/1024, t/1024}' | tee -a "$OUT/memory.txt"; }
# How long the app's own part of each picture takes while a list moves.
frames() { adb shell dumpsys gfxinfo $PKG framestats | python3 screenshots/frames.py "$1" | tee -a "$OUT/frames.txt"; adb shell dumpsys gfxinfo $PKG reset >/dev/null; }
adb shell settings put global animator_duration_scale 1
adb install -r app/build/outputs/apk/debug/app-debug.apk; adb logcat -G 16M; adb logcat -c
curl -s "http://127.0.0.1:8765/_set?big=1&heavy=1"; echo
( adb logcat -v time > "$OUT/logcat.txt" ) & LOG=$!
adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen boxlive >/dev/null
for i in $(seq 1 240); do grep -q "ready boxlive" "$OUT/logcat.txt" && break; sleep 1; [ $((i % 20)) = 0 ] && mem "loading $i"; done
shot 01-list; mem "lists are there"; sleep 45; mem "the guide too"
echo "== plays" >> "$OUT/memory.txt"
date +"play %H:%M:%S" | tee -a "$OUT/times.txt"; adb shell log -t RiggyStress play; key 23
for i in 1 2 3 4 5 6 7 8 9; do sleep 7; mem "beside the list $i"; [ $((i % 3)) = 0 ] && shot 02-beside-$i; done
adb shell log -t RiggyStress lists; frames before
adb shell input keyevent 20 20 20 20 20 20 20 20 20 20 20 20; frames "list, playing"; adb shell input keyevent 19 19 19 19 19 19; frames "list up"
key 21; sleep 1; frames opened; adb shell input keyevent 20 20 20 20 20 20 20 20 20 20 20 20; frames "categories"; shot 02-categories; key 22; sleep 1; adb shell input keyevent 19 19 19 19 19 19 19; sleep 1
adb shell log -t RiggyStress full; key 23; sleep 12; shot 03-full; mem "full screen"; sleep 15
adb shell log -t RiggyStress back; key 4; sleep 5; shot 04-back; mem "beside the list again"
adb shell log -t RiggyStress zapping
for i in $(seq 1 14); do key 20 23; sleep 3; [ $((i % 4)) = 0 ] && { mem "zapping $i"; shot 05-zap-$i; key 23; sleep 2; key 4; }; done
adb shell log -t RiggyStress held; adb shell input keyevent --longpress 20 20 20 20 20 20 20 20 20 20; sleep 1; shot 06-moved; sleep 20; mem "after it all"; shot 07-end
adb shell pidof $PKG && echo "alive" | tee -a "$OUT/times.txt" || echo "THE APP IS GONE" | tee -a "$OUT/times.txt"
kill $LOG
adb shell dumpsys activity exit-info $PKG > "$OUT/exits.txt"; adb logcat -d -b crash > "$OUT/crashes.txt"
adb shell getprop | grep -E "heap|ram|memory" > "$OUT/device.txt"; adb shell cat /proc/meminfo | head -3 >> "$OUT/device.txt"
PID=$(grep -m1 "ready boxlive" "$OUT/logcat.txt" | sed -E 's/.*\( *([0-9]+)\).*/\1/')
grep -E "RiggyStress|EventLogger.*(state|playerFailed|droppedFrames|videoDecoderInit|surfaceSize|loadError)|Target buffer|FATAL|ANR in|lowmemorykiller|has died|OutOfMemory|Detaching|Skipped|Davey|RiggyWatch" "$OUT/logcat.txt" | cut -c7-240 > "$OUT/story.txt"
grep "( *$PID)" "$OUT/logcat.txt" | grep -E "GC freed" | cut -c7-240 > "$OUT/gc.txt"
python3 - "$OUT" <<'P' | tee "$OUT/summary.txt"
import re, sys
out = sys.argv[1]; log = open(out + "/logcat.txt", errors="replace").read()
t = lambda s: sum(float(x) * k for x, k in zip(s.split(":"), (3600, 60, 1)))
def gc():
    n = ms = 0
    for l in open(out + "/gc.txt"):
        m = re.search(r"total ([\d.]+)(ms|s)", l)
        if m and "Explicit" not in l: n += 1; ms += float(m.group(1)) * (1000 if m.group(2) == "s" else 1)
    return n, ms
n, ms = gc()
play = log.find("RiggyStress"); rest = log[play:]
stops = [m.group(1) for m in re.finditer(r"state \[eventTime=[^\]]*?, (\w+)\]", rest)]
again = sum(1 for a, b in zip(stops, stops[1:]) if a == "READY" and b == "BUFFERING")
drops = sum(int(x) for x in re.findall(r"droppedFrames \[[^\]]*, (\d+)\]", rest))
print(f"stopped to buffer while playing: {again}   pictures dropped: {drops}   ran out of room: {rest.count('Target buffer size reached')}")
print(f"tidying memory (GC): {n} times, {ms/1000:.1f} s in all")
print("app stood still:", [int(x) for x in re.findall(r"Skipped (\d+) frames", rest)])
print("dead:", "FATAL" in log or "has died" in log and "com.riggyiptv.app.debug" in "".join(l for l in log.splitlines() if "has died" in l), " out of memory:", log.count("OutOfMemoryError"))
P
cat "$OUT/frames.txt" "$OUT/memory.txt" "$OUT/times.txt"; head -90 "$OUT/story.txt"
