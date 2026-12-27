#!/usr/bin/env bash
# A playlist as large as real ones, a TV with little memory, and a channel that sends as much as 4K does:
# does it go on playing, and does the app survive? Usage: stress_tv.sh OUT_DIR   (HEAP=256m)
set -u
OUT=$1; mkdir -p "$OUT"
PKG=com.riggyiptv.app.debug; S=http://10.0.2.2:8765
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.7; done; }
mem() { adb shell dumpsys meminfo $PKG | awk -v n="$1" '/Java Heap:/{j=$3} /Native Heap:/{h=$3} /Graphics:/{g=$2} /TOTAL PSS:/{t=$3} /^ *TOTAL:/{if(!t)t=$2} END{printf "%-22s java %4d MB   native %4d MB   graphics %4d MB   all %4d MB\n", n, j/1024, h/1024, g/1024, t/1024}' | tee -a "$OUT/memory.txt"; }
adb root; sleep 4; adb wait-for-device
adb shell setprop dalvik.vm.heapsize ${HEAP:-256m}; adb shell setprop dalvik.vm.heapgrowthlimit 128m; adb shell stop; sleep 4; adb shell start; sleep 12
for i in $(seq 1 90); do adb shell pm path android 2>/dev/null | grep -q package && adb shell dumpsys window 2>/dev/null | grep -q mCurrentFocus && break; sleep 2; done; sleep 10
adb install -r app/build/outputs/apk/debug/app-debug.apk; adb logcat -G 16M; adb logcat -c
curl -s "http://127.0.0.1:8765/_set?big=1&heavy=1"; echo
( adb logcat -v time > "$OUT/logcat.txt" ) & LOG=$!
adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen boxlive >/dev/null
for i in $(seq 1 240); do grep -q "ready boxlive" "$OUT/logcat.txt" && break; sleep 1; [ $((i % 20)) = 0 ] && mem "loading $i"; done
shot 01-list; mem "lists are there"; sleep 45; mem "the guide too"
echo "== plays" >> "$OUT/memory.txt"
date +"play %H:%M:%S" | tee -a "$OUT/times.txt"; adb shell log -t RiggyStress play; key 23
for i in 1 2 3 4 5 6 7 8 9; do sleep 7; mem "beside the list $i"; [ $((i % 3)) = 0 ] && shot 02-beside-$i; done
adb shell log -t RiggyStress full; key 23; sleep 12; shot 03-full; mem "full screen"; sleep 15
adb shell log -t RiggyStress back; key 4; sleep 5; shot 04-back; mem "beside the list again"
adb shell log -t RiggyStress zapping
for i in $(seq 1 14); do key 20 23; sleep 3; [ $((i % 4)) = 0 ] && { mem "zapping $i"; shot 05-zap-$i; key 23; sleep 2; key 4; }; done
adb shell log -t RiggyStress held; adb shell input keyevent --longpress 20 20 20 20 20 20 20 20 20 20; sleep 1; shot 06-moved; sleep 20; mem "after it all"; shot 07-end
adb shell pidof $PKG && echo "alive" | tee -a "$OUT/times.txt" || echo "THE APP IS GONE" | tee -a "$OUT/times.txt"
kill $LOG
adb shell dumpsys activity exit-info $PKG > "$OUT/exits.txt"; adb logcat -d -b crash > "$OUT/crashes.txt"
adb shell getprop | grep -E "heap|ram|memory" > "$OUT/device.txt"; adb shell cat /proc/meminfo | head -3 >> "$OUT/device.txt"
grep -E "RiggyStress|EventLogger: (state|isPlaying|playerFailed|droppedFrames|videoDecoderInit|videoDisabled|surfaceSize)|EventLogger: loadError|Target buffer|AndroidRuntime|FATAL|ANR in|lowmemorykiller|has died|OutOfMemory|Detaching" "$OUT/logcat.txt" | cut -c1-260 > "$OUT/story.txt"
grep -E "GC freed|Clamp target|Waiting for a blocking GC|Alloc .*GC" "$OUT/logcat.txt" | grep -i riggy | cut -c1-260 > "$OUT/gc.txt"; wc -l "$OUT/gc.txt"
cat "$OUT/memory.txt"; head -150 "$OUT/story.txt"
