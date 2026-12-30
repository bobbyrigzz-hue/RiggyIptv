#!/bin/sh
# Channels like those in 4K, for run.sh: heavy.sh MEDIA_DIR. One with as many bytes and pictures, though the pictures are small, and one
# whose pictures really are that large. The sound comes over a second after its picture.
set -e
R="$(cd "$(dirname "$0")" && pwd)/../../engine/remux.py"; cd "$1"; FF="ffmpeg -v error -y"
if [ ! -f uhd.ts ]; then
  $FF -f lavfi -i testsrc2=s=640x360:r=50 -f lavfi -i "sine=440:r=48000,pan=5.1|c0=c0|c1=c0|c2=c0|c3=0*c0|c4=0*c0|c5=0*c0" -t 40 -c:v libx264 -preset ultrafast -bf 2 -b_strategy 0 -pix_fmt yuv420p -g 100 \
    -b:v 18M -minrate 18M -maxrate 18M -bufsize 9M -x264-params nal-hrd=cbr:filler=1:scenecut=0 -c:a eac3 -b:a 384k -f mpegts u.ts
  python3 "$R" u.ts uhd.ts late=1.2; rm u.ts
fi
# A channel with its sound in two languages.
if [ ! -f two.ts ]; then
  $FF -f lavfi -i testsrc2=s=640x360:r=25 -f lavfi -i sine=440:r=48000 -f lavfi -i sine=660:r=48000 -t 40 -map 0 -map 1 -map 2 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 50 -b:v 2M -c:a eac3 -b:a 192k \
    -metadata:s:a:0 language=eng -metadata:s:a:1 language=ell -f mpegts two.ts
fi
# As channels in 4K mostly are: HEVC with ten bits, and right after each key picture come a few that are shown before it and lean on what
# was before that. And a film of it, as a file.
if [ ! -f uhdh.ts ]; then
  $FF -f lavfi -i testsrc2=s=640x360:r=50 -f lavfi -i "sine=440:r=48000,pan=5.1|c0=c0|c1=c0|c2=c0|c3=0*c0|c4=0*c0|c5=0*c0" -t 40 -c:v libx265 -preset ultrafast -pix_fmt yuv420p10le \
    -x265-params log-level=error:keyint=50:min-keyint=50:scenecut=0:open-gop=1:bframes=3:b-pyramid=1:b-adapt=0:bitrate=12000:vbv-maxrate=14000:vbv-bufsize=14000 -c:a eac3 -b:a 384k -f mpegts h.ts
  python3 "$R" h.ts uhdh.ts late=1.2; rm h.ts
fi
if [ ! -f hevc.mkv ]; then
  $FF -f lavfi -i testsrc2=s=640x360:r=24 -f lavfi -i sine=770:r=48000 -t 600 -c:v libx265 -preset ultrafast -pix_fmt yuv420p -x265-params log-level=error:keyint=240:open-gop=1 -b:v 300k -c:a aac -b:a 96k hevc.mkv
  $FF -i hevc.mkv -c copy -tag:v hvc1 -movflags +faststart hevc.mp4
fi
if [ ! -f large.ts ]; then
  $FF -f lavfi -i testsrc2=s=3840x2160:r=25 -f lavfi -i sine=440:r=48000 -t 20 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 50 -b:v 12M -maxrate 12M -bufsize 6M -c:a eac3 -b:a 192k -f mpegts l.ts
  python3 "$R" l.ts large.ts late=0.9; rm l.ts
fi
