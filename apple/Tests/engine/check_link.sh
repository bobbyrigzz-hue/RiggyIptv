#!/bin/sh
# check_link.sh APP: fails if the app takes anything but its classes from MobileVLCKit. That library has its own,
# smaller FFmpeg inside (no https) and its own clock_gettime (which doesn't answer), under the same names.
for f in "$1"/RiggyIPTV "$1"/RiggyIPTV.debug.dylib; do
  [ -f "$f" ] || continue
  nm -mu "$f" | grep "from MobileVLCKit" | grep -vE ' _OBJC_(CLASS|METACLASS)_\$_VLC' > /tmp/borrowed.txt
  nm -m "$f" | grep -E " _(avio_open2|avformat_open_input|avcodec_open2|clock_gettime)( |$)"
  if [ -s /tmp/borrowed.txt ]; then echo "error: $f takes these from VLC:"; head -40 /tmp/borrowed.txt; exit 1; fi
  echo "$f uses its own FFmpeg and clock"
done
