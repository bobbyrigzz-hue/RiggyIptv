#!/usr/bin/env bash
# Types with the remote and the TV's own keyboard, leaves the field in every way there is, and looks after each whether the
# remote still works. Usage: type_test.sh OUT_DIR
set -u
OUT=$1/typing; mkdir -p "$OUT"
PKG=com.riggyiptv.app; H=10.0.2.2:8765; N=0; S=0
say() { echo "$(date +%T) $1" | tee -a "$OUT/typing.txt"; }
shot() { S=$((S + 1)); adb exec-out screencap -p > "$OUT/$(printf %02d $S)-$1.png"; }
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.6; done; }
# What the remote is on: every word in it, or where it is.
at() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb exec-out cat /sdcard/u.xml > /tmp/u.xml; python3 - <<'P'
import xml.etree.ElementTree as E
try: root = E.parse('/tmp/u.xml').getroot()
except Exception as x: print('?', x); raise SystemExit
on = [n for n in root.iter('node') if n.get('focused') == 'true']
def words(n): return ' '.join(sorted({t.split('\u00b7')[0].strip() for m in n.iter('node') for t in [m.get('text') or m.get('content-desc') or ''] if t.strip() and not t.startswith('Press OK')}))
print(' | '.join(words(n) or n.get('bounds') for n in on) or 'nothing')
P
}
ime() { adb shell dumpsys input_method | grep -oE "mInputShown=[a-z]+|mCurMethodId=[^ ]+|mCurId=[^ ]+" | sort -u | tr '\n' ' '; }
state() { adb shell dumpsys input_method | grep -E "mInputShown|mShowRequested|mWindowVisible|mInputViewStarted|mServedView" | tr -s ' ' | tr '\n' ';' | cut -c1-900 >> "$OUT/typing.txt"; echo >> "$OUT/typing.txt"; adb shell dumpsys window | grep -E "mCurrentFocus|InputMethodTarget|imeLayeringTarget|imeInputTarget" | tr -s ' ' >> "$OUT/typing.txt"
  adb shell dumpsys input_method | grep -A40 "SoftInputShowHideHistory" | grep -E "#|reason" | tail -8 >> "$OUT/typing.txt"; }
good() { say "ok    $1"; }
bad() { N=$((N + 1)); say "FAIL  $1"; shot "fail"; state; }
# goto WORDS KEY: presses KEY until the remote is on something with these words.
goto() { local a i; for i in 1 2 3 4 5 6 7 8 9; do a=$(at); case "$a" in *"$1"*) return 0;; esac; key $2; done; bad "can't get to '$1' with $2: on '$a'"; return 1; }
opens() { key 23; for i in 1 2 3 4 5 6; do sleep 0.5; ime | grep -q "mInputShown=true" && return 0; done; bad "no keyboard for $1: $(ime)"; return 1; }
leave() { case $1 in
  enter) key 66;;
  # The keyboard's own button for being done: the last one of the last row.
  tick) if ime | grep -q leanback.ime; then key 20 20 20 22 22 22 22 22 22 22 22 22 22 23; else key 20 20 20 22 22 22 22 22 22 23; fi;;
  back) key 4 20;;
  quick) adb shell "input keyevent 66 20";;
esac; sleep 1; }
works() { local a b c d=20 u=19; a=$(at)
  # Some keyboards take Enter for themselves and stay: then Back closes them, as it would for anyone.
  if ime | grep -q "mInputShown=true"; then say "      the keyboard is still there after $1"; key 4; sleep 1; a=$(at); fi
  case "$a" in "Sign in"*) d=19; u=20;; esac
  key $d; b=$(at); key $u; c=$(at)
  # A password is dots again once it's left.
  case "$a" in Password*) a=Password; c=${c%% *};; esac
  if [ "$a" = "$b" ]; then bad "$1: stuck on '$a'"; return 1; elif [ "$a" != "$c" ]; then bad "$1: from '$a' on to '$b' and back to '$c'"; else good "$1: on '$a', on to '$b', and back"; fi; ime | grep -q "mInputShown=true" && bad "$1: the keyboard is still there"; return 0; }
fresh() { adb shell pm clear $PKG >/dev/null; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 14; key 23; sleep 2; }

curl -s "http://127.0.0.1:8765/_set?big=0.02&heavy=0"; echo
adb install -r "${APK:-/tmp/release-check.apk}"; adb logcat -G 16M; adb logcat -c; ( adb logcat -v time > "$OUT/logcat.txt" ) & LOG=$!
say "Android $(adb shell getprop ro.build.version.release) ($(adb shell getprop ro.build.version.sdk)), $(ime)"
for way in enter tick back quick enter; do
  fresh; say "== fields left with '$way'"
  for f in "Server address:http://$H" "Username:u" "Password:p"; do
    goto "${f%%:*}" 20 || break
    opens "${f%%:*}" || break
    # One letter with the keyboard's own keys: the first is where it starts.
    [ $way = tick ] && [ "${f%%:*}" = Username ] && key 23
    adb shell input text "${f#*:}"; sleep 0.8
    if [ $way != quick ]; then shot "$way-${f%%:*}"; a=$(at); case "$a" in *"${f%%:*}"*) ;; *) bad "${f%%:*} isn't to be seen while it's typed: '$a'";; esac; fi
    leave $way; shot "$way-left"
    works "$way, ${f%%:*}" || { key 4; sleep 1; say "      after Back: '$(at)'"; key 20; say "      and down: '$(at)'"; break; }
  done
done
goto "Sign in and save" 20 && key 23; sleep 12; shot signed-in; say "signed in: on '$(at)'"
key 22 23; sleep 5; shot movies; a=$(at); say "movies: on '$a'"
if goto "Search movies" 19; then
  opens "the search box" && { adb shell input text "the"; sleep 1.5; shot searching; leave enter; shot found; works "found films"; }
fi
# Away and back while something is being typed.
fresh; goto "Server address" 20 && opens "the address" && { adb shell input text "abc"; key 3; sleep 3; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 4; shot returned; say "returned: on '$(at)', $(ime)"; ime | grep -q "mInputShown=true" && key 4; key 4; sleep 1; say "      after Back: '$(at)'"; works "after coming back"; }
adb shell pidof $PKG >/dev/null && good "alive" || bad "the app is gone"
adb logcat -d -b crash > "$OUT/crashes.txt"; [ -s "$OUT/crashes.txt" ] && grep -q "$PKG" "$OUT/crashes.txt" && bad "crashes"
say "failed: $N"
kill $LOG; adb uninstall $PKG >/dev/null
