#!/bin/sh
# Test pictures with a clock on them, for mock_provider.py: make_media.sh OUT_DIR
set -e
mkdir -p "$1"; cd "$1"
FF="ffmpeg -v error -y"
V="-c:v libx264 -preset ultrafast -tune zerolatency -pix_fmt yuv420p -g 50 -b:v 1500k -maxrate 1500k -bufsize 1500k"
[ -f live.ts ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=440 -t 60 $V -c:a aac -b:a 96k -f mpegts live.ts
[ -f catchup.ts ] || $FF -f lavfi -i testsrc2=s=854x480:r=25 -f lavfi -i sine=330 -t 600 $V -b:v 600k -c:a aac -b:a 64k -f mpegts catchup.ts
printf '1\n00:00:02,000 --> 00:00:08,000\nHello from the subtitles\n\n2\n00:05:00,000 --> 00:05:20,000\nFive minutes in\n' > s.srt
# The MP4 keeps its index at the end of the file, as many providers' films do.
[ -f movie.mp4 ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=550 -t 900 $V -c:a aac movie.mp4
[ -f movie.mkv ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=660 -i s.srt -t 900 $V -c:a aac -c:s srt movie.mkv
# As much as a 4K channel sends, for stress_tv.sh. Without sound: an emulator's sound keeps a time of its own: HEAVY=1 make_media.sh OUT_DIR
if [ -n "${HEAVY:-}" ] && [ ! -f heavy.ts ]; then
  $FF -f lavfi -i testsrc2=s=1280x720:r=50 -t 20 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 50 -b:v 25M -minrate 25M -maxrate 25M -bufsize 25M -x264-params nal-hrd=cbr:force-cfr=1 -f mpegts heavy20.ts
  $FF -stream_loop 9 -i heavy20.ts -t 180 -c copy -f mpegts heavy.ts; rm heavy20.ts
fi
ls -la
