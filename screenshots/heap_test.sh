#!/usr/bin/env bash
# What the app's memory is used for while a full-size playlist is loaded, by the code that asked for it. Usage: heap_test.sh OUT_DIR
set -u
OUT=$1; mkdir -p "$OUT"
PKG=com.riggyiptv.app; H=10.0.2.2:8765
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.6; done; }
type() { key 23; sleep 1.5; adb shell input text "$1"; sleep 0.8; key 66; sleep 1.2; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
curl -s "http://127.0.0.1:8765/_set?big=1&heavy=1"; echo
adb root; sleep 3; adb wait-for-device; adb shell id
adb shell setprop persist.traced.enable 1; adb shell setprop persist.heapprofd.enable 1; sleep 2
adb shell getprop | grep -E "heapprofd|traced|ro.build.type|ro.debuggable" | tee "$OUT/props.txt"
adb install -r /tmp/release-check.apk; adb logcat -c
adb shell cmd package compile -m speed-profile -f $PKG
cat > /tmp/heap.cfg <<'C'
buffers { size_kb: 131072 fill_policy: RING_BUFFER }
data_sources { config { name: "android.heapprofd" heapprofd_config {
  sampling_interval_bytes: 8192 process_cmdline: "com.riggyiptv.app" shmem_size_bytes: 16777216 block_client: true
  continuous_dump_config { dump_phase_ms: 1000 dump_interval_ms: 2000 } } } }
duration_ms: 40000
C
adb push /tmp/heap.cfg /data/local/tmp/heap.cfg
adb shell am start -W -n $PKG/.MainActivity; sleep 12
adb shell dumpsys meminfo $PKG > "$OUT/meminfo-0.txt"; adb shell dumpsys gfxinfo $PKG > "$OUT/gfxinfo-0.txt"
key 23; sleep 2; key 20 20; type "http://$H"; type u; type p; shot ready
adb shell "cat /data/local/tmp/heap.cfg | perfetto --txt -c - -o /data/misc/perfetto-traces/heap.pftrace" > "$OUT/perfetto.txt" 2>&1 & P=$!
sleep 4; key 23
for i in $(seq 1 14); do adb shell dumpsys meminfo $PKG > "$OUT/meminfo-$i.txt"; adb shell dumpsys gfxinfo $PKG > "$OUT/gfxinfo-$i.txt"; [ $((i % 3)) = 0 ] && shot at-$i; done
wait $P; adb pull /data/misc/perfetto-traces/heap.pftrace "$OUT/heap.pftrace"
adb shell pidof $PKG; adb logcat -d | grep -iE "heapprofd|riggy" | tail -200 > "$OUT/logcat.txt"
