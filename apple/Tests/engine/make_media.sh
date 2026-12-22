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
ls -la
