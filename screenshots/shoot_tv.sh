#!/usr/bin/env bash
# Takes 1920x1080 store screenshots of the Fire TV / Android TV app on the emulator.
# Usage: shoot_tv.sh OUT_DIR   (the demo server must be running on the host at port 8765)
set -u
OUT=$1; mkdir -p "$OUT"
PKG=com.riggyiptv.app.debug
BASE=http://10.0.2.2:8765
for pair in 1-home:home 2-live:live 3-guide:guide 4-movies:movies 5-movie:movie 6-series:show 7-player:player; do
  name=${pair%%:*}; screen=${pair##*:}
  adb shell am force-stop $PKG
  adb logcat -c
  adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoPlaylist $BASE/demo.m3u --es demoEpg $BASE/guide.xml --es demoScreen $screen
  for i in $(seq 1 150); do
    adb logcat -d -s RiggyDemo:I | grep -q "ready $screen" && break
    sleep 1
  done
  sleep 2
  adb exec-out screencap -p > "$OUT/FireTV-$name.png"
  echo "shot $name"
done
