#!/bin/sh
# check_link.sh APP: fails if our engine would use the FFmpeg inside MobileVLCKit (no https) instead of its own.
for f in "$1"/RiggyIPTV "$1"/RiggyIPTV.debug.dylib; do
  [ -f "$f" ] || continue
  nm -mu "$f" | grep "from MobileVLCKit" | grep -E " _(av|sws_|swr_|ff_|mpv_|gnutls_)" > /tmp/borrowed.txt
  nm -m "$f" | grep -E " _(avio_open2|avformat_open_input|avcodec_open2)( |$)"
  if [ -s /tmp/borrowed.txt ]; then echo "error: $f takes these from VLC:"; head -40 /tmp/borrowed.txt; exit 1; fi
  echo "$f uses its own FFmpeg"
done
