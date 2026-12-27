#!/usr/bin/env bash
# Types a playlist in with the remote and Google's keyboard for TVs, several times over, and looks after every field whether
# the remote still works. Usage: type_test.sh OUT_DIR
set -u
OUT=$1/typing; mkdir -p "$OUT"
PKG=com.riggyiptv.app; H=10.0.2.2:8765
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
say() { echo "$(date +%T) $1" | tee -a "$OUT/typing.txt"; }
key() { for k in "$@"; do adb shell input keyevent $k; sleep 0.7; done; }
# What the remote is on: the words of the line that has it.
at() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml | python3 -c "
import re,sys
x=sys.stdin.read(); m=[n for n in re.findall(r'<node [^>]*>',x) if 'focused=\"true\"' in n]
print(' | '.join((re.search(r'text=\"([^\"]*)\"',n).group(1) or re.search(r'content-desc=\"([^\"]*)\"',n).group(1) or re.search(r'bounds=\"([^\"]*)\"',n).group(1)) for n in m) or 'nothing')"; }
state() { adb shell dumpsys input_method | grep -E "mInputShown|mShowRequested|mWindowVisible|mDecorViewVisible|mInputViewStarted|mInputStarted|mServedView|mIsInputViewShown|mShowInputRequested" | tr -s ' ' | tr '\n' ';' | cut -c1-600 | tee -a "$OUT/typing.txt"; echo | tee -a "$OUT/typing.txt"; adb shell dumpsys window | grep -E "mCurrentFocus|mInputMethodTarget|imeLayeringTarget|mFocusedWindow" | tr -s ' ' | tee -a "$OUT/typing.txt"; }
curl -s "http://127.0.0.1:8765/_set?big=0.02&heavy=0"; echo
adb install -r /tmp/release-check.apk; adb logcat -G 16M; adb logcat -c; ( adb logcat -v time > "$OUT/logcat.txt" ) & LOG=$!
for n in 1 2 3 4 5 6; do
  adb shell pm clear $PKG >/dev/null; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 14
  key 23; sleep 2; key 20; say "== $n, on: $(at)"
  for w in "http://$H" u p; do
    key 20 23; sleep 1.2; adb shell input text "$w"; sleep 0.8; [ $n = 1 ] && shot "$n-keyboard-${#w}"
    # Every other time as a hardware keyboard would, and otherwise with the keyboard's own button.
    adb shell input keyevent 66; sleep 1.2; a=$(at); key 20; b=$(at); say "after '$w': on '$a', then down to '$b'"
    if [ "$a" = "$b" ]; then say "   THE REMOTE IS STUCK"; shot "$n-stuck"; state; key 20; say "   down again: '$(at)'"; key 4; sleep 1; say "   after Back: '$(at)'"; shot "$n-after-back"; key 20; say "   down after Back: '$(at)'"; state; break; fi
    key 19
  done
  shot "$n-end"
done
kill $LOG; adb uninstall $PKG >/dev/null
