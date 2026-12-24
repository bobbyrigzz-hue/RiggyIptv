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
opening() { adb logcat -c; adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen opening --ef hold $1 >/dev/null
  for i in $(seq 1 60); do adb logcat -d -s RiggyDemo:I | grep -q "ready opening" && break; sleep 0.5; done; shot $2; }
for h in 0.02 0.3 0.6 0.9 1.25 1.6 2.0; do adb shell pm clear $PKG >/dev/null; opening $h 03-opening-full-$h; done
adb shell pm clear $PKG >/dev/null; open home; sleep 25
for h in 0.4 1.3; do adb shell am force-stop $PKG; opening $h 04-opening-quick-$h; done
# And without stopping: pictures as fast as they come, and how smoothly it was drawn.
adb shell am force-stop $PKG; adb logcat -c; adb shell am start -n $PKG/com.riggyiptv.app.MainActivity >/dev/null; for i in 1 2 3 4; do shot 05-opening-run-$i; done
adb logcat -d -s AndroidRuntime:E | grep -v '^-----' | head -40 | sed "s/^/opening: /" >> "$OUT/crashes.txt"
n=10
for s in home live guide catchup catchupday movies movie series show favourites search settings playlists addplaylist vpn player film mini; do
  open $s
  for i in $(seq 1 90); do adb logcat -d -s RiggyDemo:I | grep -qw "ready $s" && break; sleep 1; done
  sleep 1; shot $n-$s
  case $s in
    home) key 21; shot $n-home-menu; key 20 20; shot $n-home-menu-live; key 23; sleep 2; shot $n-from-menu-live; key 22 20 20; shot $n-live-list; key 22 22; shot $n-live-detail; key 4; shot $n-live-back;;
    live) key 23; sleep 7; key 21; sleep 1.5; shot $n-player-channels; key 20 20 23; sleep 6; key 23; shot $n-player-controls;;
    film) key 22; sleep 0.3; shot $n-film-skip; sleep 5; key 23; shot $n-film-controls;;
    mini) key 21; shot $n-mini-menu;;
  esac
  adb logcat -d -s AndroidRuntime:E | grep -v '^-----' | head -40 | sed "s/^/$s: /" >> "$OUT/crashes.txt"
  n=$((n+1))
done
