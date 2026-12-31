#!/usr/bin/env bash
# On an Android TV emulator: self test against the pretend provider, then every screen, then the remote control.
# Usage: check_tv.sh OUT_DIR   (mock_provider.py must be running on the host at port 8765)
set -u
OUT=$1; mkdir -p "$OUT"
PKG=com.riggyiptv.app.debug; S=http://10.0.2.2:8765
open() { adb shell am force-stop $PKG; adb logcat -c; adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen $1 >/dev/null; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; echo "shot $1"; }
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.7; done; }
# What stopped the app is kept, and said at once.
down=0
crashed() { adb logcat -d -s AndroidRuntime:E | grep -v '^-----' | head -60 | sed "s/^/$1: /" > /tmp/crash.txt; cat /tmp/crash.txt >> "$OUT/crashes.txt"
  grep -q "FATAL EXCEPTION" /tmp/crash.txt && { down=$((down+1)); echo "FAIL  $1: the app stopped by itself"; grep -A3 "Caused by" /tmp/crash.txt | grep -v "at java.lang.reflect\|at android\|InvocationTarget" | tail -4 | cut -c1-300; }; }
# A fresh emulator can take a while to be on the network.
for i in $(seq 1 60); do adb shell ping -c 1 -W 1 10.0.2.2 2>/dev/null | grep -q "1 received\|1 packets received" && break; sleep 1; done; echo "on the network after $i s"
shot 00-boot
adb shell am start -n $PKG/com.riggyiptv.app.MainActivity >/dev/null; sleep 12; shot 01-first-run
open selftest
for i in $(seq 1 1200); do adb logcat -d -s RiggyTest:I | grep -qE ": done" && break; sleep 1; [ $((i % 100)) = 0 ] && shot 02-test-$i; done
adb logcat -d -s RiggyTest:I AndroidRuntime:E | sed 's/.*RiggyTest: //' | tee "$OUT/selftest.txt"
grep -q "^done" "$OUT/selftest.txt" || echo "FAIL  the test didn't get to its end" | tee -a "$OUT/selftest.txt"
adb logcat -d | grep -E "EventLogger|MediaCodec|OMX|AudioTrack|AudioFlinger|C2|Codec|RiggyTest|ExoPlayer|Choreographer" > "$OUT/logcat.txt"
# On other versions of Android the test and a few pages are enough.
if [ -n "${ONLY_TEST:-}" ]; then
  for s in $ONLY_TEST; do
    open $s; for i in $(seq 1 90); do adb logcat -d -s RiggyDemo:I | grep -qw "ready $s" && break; sleep 1; done; sleep 2; shot 10-$s
    case $s in movie|show) key 20; sleep 1; shot 10-$s-down;; live|boxlive) key 23; sleep 7; shot 10-$s-picture;;
      # A film with a wide picture that can't be had, and one that has none.
      movies) key 22 23; sleep 2; shot 10-$s-second; key 4; sleep 1; key 22 23; sleep 2; shot 10-$s-third;; esac
    crashed $s
  done
  exit 0
fi
# The opening, stopped at a few points: with nothing saved, then with everything saved.
opening() { adb shell am force-stop $PKG; sleep 1; adb logcat -c; sleep 0.5; adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen opening --ef hold $1 >/dev/null
  # Only what this start of the app has written: the log isn't always empty after clearing it.
  for i in $(seq 1 60); do pid=$(adb shell pidof $PKG | tr -d '\r'); [ -n "$pid" ] && adb logcat -d --pid=$pid -s RiggyDemo:I | grep -q "ready opening" && break; sleep 0.5; done; shot $2; }
adb shell settings put global animator_duration_scale 1
for h in 0.6 1.6; do adb shell pm clear $PKG >/dev/null; opening $h 03-opening-full-$h; done
adb shell pm clear $PKG >/dev/null; open home; sleep 25
for h in 0.4 1.3; do adb shell am force-stop $PKG; opening $h 04-opening-quick-$h; done
# And without stopping, filmed: reopening with saved lists, then a first start.
film() { adb shell "screenrecord --time-limit $2 --bit-rate 12000000 /sdcard/o.mp4" & sleep 1; eval "$3"; wait $!; sleep 1; adb pull /sdcard/o.mp4 "$OUT/$1.mp4" >/dev/null; }
adb shell am force-stop $PKG; sleep 1
film 05-quick 8 "adb shell am start -n $PKG/com.riggyiptv.app.MainActivity >/dev/null"
adb shell pm clear $PKG >/dev/null; sleep 1
film 06-first 16 "adb shell am start -n $PKG/com.riggyiptv.app.MainActivity --es demoServer $S --es demoScreen opening >/dev/null"
shot 06-first-end
crashed opening
adb shell settings put global animator_duration_scale 0
# How long the app's own part of each picture takes while the home turns and slides.
frames() { adb shell dumpsys gfxinfo $PKG framestats | python3 screenshots/frames.py $1 | tee -a "$OUT/frames.txt"; adb shell dumpsys gfxinfo $PKG reset >/dev/null; }
n=10
for s in home line lineslow live guide catchup catchupday movies movie series show favourites search settings playlists addplaylist vpn player film mini slow going boxgoing boxhome boxlands boxlive boxmovies boxguide boxcatchup boxfavourites boxsearch boxsettings boxtown boxplayer episode; do
  # The Classic box is looked at with a playlist of many countries.
  [ $s = boxhome ] && { adb shell pm clear $PKG >/dev/null; curl -s "http://127.0.0.1:8765/_set?big=0.05&vip=1"; echo; }
  open $s
  for i in $(seq 1 90); do adb logcat -d -s RiggyDemo:I | grep -qw "ready $s" && break; sleep 1; done
  sleep 1; shot $n-$s
  case $s in
    home) key 21; shot $n-home-menu; key 20 20; shot $n-home-menu-live; key 23; sleep 2; shot $n-from-menu-live; key 22 20 20; shot $n-live-list; key 22 22; shot $n-live-detail; key 4; shot $n-live-back;;
    live) key 23; sleep 7; key 21; sleep 1.5; shot $n-player-channels; key 20 20 23; sleep 6; key 23; shot $n-player-controls;;
    film) key 22; sleep 0.3; shot $n-film-skip; sleep 5; key 23; shot $n-film-controls;;
    boxhome) key 20 20; shot $n-a-country; key 23; shot $n-b-open; key 20 20; shot $n-c-category; key 22; sleep 1; shot $n-d-movies; key 22 22; sleep 0.5; shot $n-e-guide; key 21 21 21; sleep 0.5; shot $n-f-back
      adb shell settings put global animator_duration_scale 1; frames start; key 20 20 20 20 19 19; frames turning; key 22 22 22 21 21 21; frames sliding
      film home-moves 9 "adb shell input keyevent 20 20 20 19 22 22 21 21; sleep 1"; adb shell settings put global animator_duration_scale 0
      key 23; sleep 1.5; shot $n-g-list; key 23; sleep 8; shot $n-h-beside; key 4; sleep 1.5; shot $n-i-home-playing; key 82; sleep 1; shot $n-j-stopped; key 19 19 19 19 19 19 19; shot $n-k-last; key 4; shot $n-l-again;;
    # Two countries, how much is left with them, and the home after that.
    boxlands) key 23; key 22 23; sleep 2; shot $n-lands-two; key 19; shot $n-lands-rest; key 23; sleep 1.5; shot $n-lands-without; key 4; sleep 2; shot $n-lands-home; key 20 20 20 20 20 20; shot $n-lands-home-down;;
    boxlive) key 23; sleep 7; shot $n-box-picture; key 20 20; shot $n-box-list; key 21; sleep 1; shot $n-box-groups; key 22; key 22; shot $n-box-buttons; key 22 23; shot $n-box-keys; key 20; shot $n-box-keys2; key 19 21 21; shot $n-box-returned; key 23; sleep 1.5; shot $n-box-full; key 23; sleep 1; shot $n-box-panel; adb shell log -t RiggyWatch back; key 4; shot $n-box-panel-closed; key 22; shot $n-box-controls; key 4 4; sleep 2; shot $n-box-back; key 10; shot $n-box-typed; sleep 7; shot $n-box-tuned;;
    boxmovies) key 19; shot $n-box-search; key 23; sleep 2; adb shell input text mid; sleep 2; shot $n-box-search-typing; key 66; sleep 2; shot $n-box-search-found; key 4; sleep 1; shot $n-box-search-left
      key 22 20; sleep 1.5; shot $n-box-posters; key 23; sleep 2; shot $n-box-film; key 4; sleep 1; shot $n-box-film-back; key 82; shot $n-box-film-heart; key 21 21; shot $n-box-film-groups; key 20 23; sleep 1.5; shot $n-box-film-group
      key 4; sleep 1.5; key 22; key 19; shot $n-home-search-row; key 23; sleep 2.5; shot $n-home-search-open; adb shell input text lost; sleep 2; key 66; sleep 1.5; shot $n-home-search-found;;
    boxguide) key 20 20 22; shot $n-box-guide-moved; key 22 22 22 22; sleep 1; shot $n-box-guide-later; key 21 21 21 21 21 21; sleep 1; shot $n-box-guide-past; key 22 22 22; key 23; sleep 1; shot $n-box-guide-ok
      key 4; sleep 1.5; shot $n-box-guide-left;;
    guide) key 20 20 22; shot $n-guide-moved; key 21 21 21 21; sleep 1; shot $n-guide-menu;;
    boxcatchup) key 20 20 22; sleep 1; shot $n-box-keepers; key 23; sleep 2.5; key 20 20 20; shot $n-box-past; key 23; sleep 6; shot $n-box-past-plays; key 4; sleep 2; shot $n-box-past-back; key 4; sleep 1.5; shot $n-box-keepers-back;;
    mini) key 21; shot $n-mini-menu;;
    # The next one shows itself; not now, says somebody, and it ends there: back on the series' page.
    episode) key 22; shot $n-episode-stay; key 23; sleep 2; shot $n-episode-stays; key 23; sleep 1.5; shot $n-episode-controls; sleep 26; shot $n-episode-over;;
    # The same film in 4K and back.
    movie) key 22; shot $n-movie-quality; key 23; sleep 2.5; shot $n-movie-4k; key 23; sleep 2; shot $n-movie-back;;
    # OK takes the lighter one; the button with the kind of picture goes on to the next.
    slow) key 23; sleep 5; shot $n-slow-lighter; key 23; sleep 1; shot $n-slow-controls; key 22 22 22 22; shot $n-slow-quality; key 23 23; sleep 6; shot $n-slow-round; key 4 4; sleep 1.5; shot $n-slow-closed;;
    # The next episode, a new one, and one of them taken away.
    going) key 20 20 20; shot $n-going-row; key 22; shot $n-going-second; key 21; key 82; sleep 1.5; shot $n-going-away;;
    boxgoing) key 22 22; sleep 1; shot $n-box-going-series; key 21; sleep 1; shot $n-box-going-movies;;
    boxsettings) key 20; shot $n-box-update; key 23; sleep 0.7; shot $n-box-updating; sleep 14; shot $n-box-updated;;
  esac
  crashed $s
  adb logcat -d -v time | grep -E "RiggyWatch|Choreographer|EventLogger.*(state|playerFailed|surfaceSize|droppedFrames)|ANR in" | sed "s/^/$s: /" >> "$OUT/stops.txt"
  n=$((n+1))
  # Then the pictures of all the others would say nothing either.
  [ $down -ge 3 ] && { echo "FAIL  it stopped three times: no more pictures"; break; }
done
# The app as it is released, without any of the test's own ways in: a first start, the home, the towns and Settings.
if [ -f /tmp/release-check.apk ]; then
  adb uninstall $PKG >/dev/null; adb install -r /tmp/release-check.apk; adb logcat -c
  adb shell am start -n com.riggyiptv.app/com.riggyiptv.app.MainActivity >/dev/null; sleep 14; shot 90-release-home
  key 22 22; sleep 1; shot 91-release-series; key 21 21 21; sleep 1; shot 92-release-settings; key 20 20 23; sleep 3; shot 93-release-weather
  key 4 20 20 23; sleep 2; shot 94-release-all-settings; key 4 22 23; sleep 2; shot 95-release-add
  crashed release
fi
# It's all right when nothing failed and it never stopped.
[ $down = 0 ] && ! grep -q "^FAIL" "$OUT/selftest.txt"
