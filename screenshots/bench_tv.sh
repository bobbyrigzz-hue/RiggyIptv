#!/usr/bin/env bash
# The old version and the new one on the same emulator, one after the other and twice over. Usage: bench_tv.sh OUT_DIR
set -u
OUT=$1; mkdir -p "$OUT"; PKG=com.riggyiptv.app; S=http://10.0.2.2:8765
curl -s "http://127.0.0.1:8765/_set?big=1&heavy=0"; echo
# What Google's own services do after a first start would be in the way.
sleep 90
for round in 1 2; do for v in old new; do
  adb uninstall $PKG >/dev/null; adb install -r /tmp/$v.apk; adb shell cmd package compile -m speed-profile -f $PKG; adb logcat -c
  adb shell am start -W -n $PKG/.MainActivity --es demoServer $S --es demoScreen bench >/dev/null
  for i in $(seq 1 100); do adb logcat -d -s RiggyBench | grep -q "done" && break; sleep 5; done
  adb logcat -d -s RiggyBench | grep RiggyBench | sed -E "s/.*RiggyBench.*: /$v $round /" | tee -a "$OUT/bench.txt"
done; done
python3 - "$OUT" <<'P' | tee "$OUT/summary.txt"
import sys, collections
t = collections.defaultdict(list)
for l in open(sys.argv[1] + "/bench.txt"):
    f = l.split()
    if len(f) >= 5 and f[4] == "ms": t[(f[2], f[0])].append(int(f[3]))
for k in ("channels", "films", "series", "guide", "m3u", "town"):
    a, b = t.get((k, "old"), [0]), t.get((k, "new"), [0])
    print(f"{k:10s} old {min(a):6d} ms (usually {sorted(a)[len(a)//2]})   new {min(b):6d} ms (usually {sorted(b)[len(b)//2]})   {min(a) / max(1, min(b)):.1f} times")
P
