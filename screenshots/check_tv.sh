#!/usr/bin/env bash
# On an Android TV emulator: self test against the pretend provider, then every screen, then the remote control.
# Usage: check_tv.sh OUT_DIR   (mock_provider.py must be running on the host at port 8765)
set -u
OUT=$1; mkdir -p "$OUT"
PKG=com.riggyiptv.app.debug; S=http://10.0.2.2:8765
open() { adb shell am force-stop $PKG; adb logcat -c; adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen $1 >/dev/null; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; echo "shot $1"; }
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.7; done; }
shot 00-boot
adb shell am start -n $PKG/com.riggyiptv.app.MainActivity >/dev/null; sleep 12; shot 01-first-run
open selftest
for i in $(seq 1 700); do adb logcat -d -s RiggyTest:I | grep -q "done" && break; sleep 1; [ $((i % 100)) = 0 ] && shot 02-test-$i; done
adb logcat -d -s RiggyTest:I AndroidRuntime:E | sed 's/.*RiggyTest: //' | tee "$OUT/selftest.txt"
adb logcat -d | grep -E "EventLogger|MediaCodec|OMX|AudioTrack|AudioFlinger|C2|Codec|RiggyTest|ExoPlayer|Choreographer" > "$OUT/logcat.txt"
[ -n "${ONLY_TEST:-}" ] && exit 0
# The opening, stopped at a few points: with nothing saved, then with everything saved.
opening() { adb shell am force-stop $PKG; sleep 1; adb logcat -c; sleep 0.5; adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen opening --ef hold $1 >/dev/null
  for i in $(seq 1 60); do adb logcat -d -s RiggyDemo:I | grep -q "ready opening" && break; sleep 0.5; done; shot $2; }
adb shell settings put global animator_duration_scale 1

look() { adb logcat -d > $OUT/log-$1.txt; adb shell dumpsys gfxinfo $PKG | head -75 > $OUT/gfx-$1.txt; adb shell dumpsys meminfo $PKG > $OUT/mem-$1.txt; adb shell dumpsys SurfaceFlinger --list > $OUT/sf-$1.txt; adb shell dumpsys window | grep -E "mCurrentFocus|mFocusedApp" > $OUT/act-$1.txt; adb shell cat /proc/meminfo | head -5 >> $OUT/mem-$1.txt; }
for n in 1 2 3 4; do
  adb shell pm clear $PKG >/dev/null; opening 1.6 a$n; look a$n; sleep 2; shot a${n}b
done
adb shell pm clear $PKG >/dev/null; open home; sleep 25; look home
for n in 1 2 3; do opening 1.3 b$n; look b$n; sleep 2; shot b${n}b; done
