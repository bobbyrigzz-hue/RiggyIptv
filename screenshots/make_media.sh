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
# A film with sound in two languages, and three subtitles in two.
printf '1\n00:00:00,500 --> 00:01:50,000\nHello from the subtitles\n' > en.srt
printf '1\n00:00:00,500 --> 00:01:50,000\n[a tone] Hello from the subtitles\n' > sdh.srt
printf '1\n00:00:00,500 --> 00:01:50,000\nΓειά σου από τους υπότιτλους\n' > el.srt
[ -f words.mkv ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=440 -f lavfi -i sine=660 -i en.srt -i sdh.srt -i el.srt -t 120 -map 0:v -map 1:a -map 2:a -map 3 -map 4 -map 5 $V -c:a aac -c:s srt \
  -metadata:s:a:0 language=eng -metadata:s:a:1 language=ell -metadata:s:s:0 language=eng -metadata:s:s:1 language=eng -metadata:s:s:1 title=SDH -metadata:s:s:2 language=ell words.mkv
# The other kinds of picture and sound that channels come in (20 seconds each).
T="-f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=440 -t 20"
[ -f hevc.ts ] || $FF $T -c:v libx265 -preset ultrafast -pix_fmt yuv420p -x265-params log-level=error:keyint=50 -c:a aac -b:a 96k -f mpegts hevc.ts
[ -f mp2.ts ] || $FF $T $V -c:a mp2 -b:a 192k -f mpegts mp2.ts
[ -f mp3.ts ] || $FF $T $V -c:a libmp3lame -b:a 128k -f mpegts mp3.ts
[ -f ac3.ts ] || $FF $T $V -c:a ac3 -b:a 192k -f mpegts ac3.ts
[ -f eac3.ts ] || $FF $T $V -ac 6 -c:a eac3 -b:a 384k -f mpegts eac3.ts
[ -f dts.mkv ] || $FF $T $V -ar 48000 -ac 2 -c:a dca -strict -2 -b:a 768k dts.mkv
[ -f dts.ts ] || $FF -i dts.mkv -c copy -f mpegts dts.ts
[ -f mpeg2.ts ] || $FF -f lavfi -i testsrc2=s=720x576:r=25 -f lavfi -i sine=440 -t 20 -c:v mpeg2video -g 12 -b:v 3000k -c:a mp2 -b:a 192k -f mpegts mpeg2.ts
# As much as a 4K channel sends, for stress_tv.sh. Without sound: an emulator's sound keeps a time of its own: HEAVY=1 make_media.sh OUT_DIR
if [ -n "${HEAVY:-}" ] && [ ! -f heavy.ts ]; then
  $FF -f lavfi -i testsrc2=s=1280x720:r=50 -t 20 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 50 -b:v 25M -minrate 25M -maxrate 25M -bufsize 25M -x264-params nal-hrd=cbr:force-cfr=1 -f mpegts heavy20.ts
  $FF -stream_loop 9 -i heavy20.ts -t 180 -c copy -f mpegts heavy.ts; rm heavy20.ts
fi
ls -la
