#!/usr/bin/env bash
# The app exactly as people get it, with a playlist as large as real ones that is typed in with the remote: how long until
# everything is there, how much memory that takes, and how quickly it opens again. Usage: stress_release.sh OUT_DIR
set -u
OUT=$1/release; mkdir -p "$OUT"
PKG=com.riggyiptv.app; H=10.0.2.2:8765
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.6; done; }
mem() { adb shell dumpsys meminfo $PKG | awk -v n="$1" '/Java Heap:/{j=$3} /Native Heap:/{h=$3} /TOTAL PSS:/{t=$3} /^ *TOTAL:/{if(!t)t=$2} END{printf "%-16s java %4d MB   native %4d MB   all %4d MB\n", n, j/1024, h/1024, t/1024}' | tee -a "$OUT/memory.txt"; }
frames() { adb shell dumpsys gfxinfo $PKG framestats | python3 screenshots/frames.py "$1" | tee -a "$OUT/frames.txt"; adb shell dumpsys gfxinfo $PKG reset >/dev/null; }
say() { echo "$(date +%s.%2N) $1" | tee -a "$OUT/times.txt"; }
curl -s "http://127.0.0.1:8765/_set?big=1&heavy=1"; echo
for a in get_live_categories get_live_streams get_vod_categories get_vod_streams get_series_categories get_series; do curl -s -H "Host: $H" "http://127.0.0.1:8765/player_api.php?username=u&password=p&action=$a" -o /dev/null -w "$a %{size_download}\n"; done
curl -s -H "Host: $H" "http://127.0.0.1:8765/xmltv.php" -o /dev/null -w "guide %{size_download}\n"
adb install -r /tmp/release-check.apk; adb logcat -G 16M; adb logcat -c
# As the store and the Downloader do: made ready with the profile that comes with it.
adb shell cmd package compile -m speed-profile -f $PKG
( adb logcat -v time > "$OUT/logcat.txt" ) & LOG=$!
adb shell am start -W -n $PKG/.MainActivity | grep -E "TotalTime|WaitTime"; sleep 14; shot 01-first
key 23; sleep 2; shot 02-form
# After each field the remote is on the next one by itself, and after the last on the button.
type() { key 23; sleep 1.5; adb shell input text "$1"; sleep 0.8; key 66; sleep 1.2; }
key 20 20; type "http://$H"; type u; type p; shot 04-ready; say "signs in"; key 23
for i in $(seq 1 45); do mem "loading $i"; [ $((i % 5)) = 0 ] && shot 05-loading-$i; done
say "looked at"; shot 06-home; frames start
key 20 20 20 20; key 22 22 22 21 21 21; frames "home"
key 23; sleep 3; shot 07-live; frames opened; adb shell input keyevent 20 20 20 20 20 20 20 20 20 20 20 20 20 20 20 20; frames "channels"; shot 08-channels
key 23; sleep 10; shot 09-beside; mem "beside the list"; frames settle; adb shell input keyevent 20 20 20 20 20 20 20 20 20 20 20 20 20 20 20 20; frames "channels, playing"
key 23; sleep 8; shot 10-full; mem "full screen"; key 4 4 4; sleep 1
for n in 1 2 3; do adb shell am force-stop $PKG; sleep 2; say "opened again"; adb shell am start -W -n $PKG/.MainActivity | grep -E "TotalTime|WaitTime" | tee -a "$OUT/times.txt"
  for i in 1 2 3 4 5 6 7 8; do shot 1$n-again-$i; done; say "eight pictures later"; mem "again $n"; done
adb shell pidof $PKG && say alive || say "THE APP IS GONE"
kill $LOG; adb logcat -d -b crash > "$OUT/crashes.txt"
grep -E "GC freed" "$OUT/logcat.txt" | grep -v Explicit | grep "v.app\|riggy" | cut -c7-200 > "$OUT/gc.txt"
grep -E "asked|given" /tmp/mock.log > "$OUT/asked.txt"
adb uninstall $PKG > /dev/null
