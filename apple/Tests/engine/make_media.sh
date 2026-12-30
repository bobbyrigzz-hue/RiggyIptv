#!/bin/sh
# Test pictures with a clock on them, for mock_provider.py: make_media.sh OUT_DIR
set -e -x
HERE="$(cd "$(dirname "$0")" && pwd)"; R="$HERE/remux.py"
mkdir -p "$1"; cd "$1"
# (None of these takes longer than two minutes, unless something's wrong.)
FF="timeout 400 ffmpeg -nostdin -v error -y"
V="-c:v libx264 -preset ultrafast -tune zerolatency -pix_fmt yuv420p -g 50 -b:v 1500k -maxrate 1500k -bufsize 1500k"
[ -f live.ts ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=440 -t 60 $V -c:a aac -b:a 96k -f mpegts live.ts
[ -f catchup.ts ] || $FF -f lavfi -i testsrc2=s=854x480:r=25 -f lavfi -i sine=330 -t 600 $V -b:v 600k -c:a aac -b:a 64k -f mpegts catchup.ts
printf '1\n00:00:02,000 --> 00:00:08,000\nHello from the subtitles\n\n2\n00:05:00,000 --> 00:05:20,000\nFive minutes in\n' > s.srt
# The MP4 keeps its index at the end of the file, as many providers' films do.
[ -f movie.mp4 ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=550 -t 900 $V -c:a aac movie.mp4
[ -f movie.mkv ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=660 -i s.srt -t 900 $V -c:a aac -c:s srt movie.mkv
# The other kinds of picture and sound that channels come in (20 seconds each).
T="-f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=440 -t 20"; A="-c:a aac -b:a 96k"
[ -f hevc.ts ] || $FF $T -c:v libx265 -preset ultrafast -pix_fmt yuv420p -x265-params log-level=error:keyint=50 $A -f mpegts hevc.ts
[ -f hevc10.ts ] || $FF $T -c:v libx265 -preset ultrafast -pix_fmt yuv420p10le -x265-params log-level=error:keyint=50 $A -f mpegts hevc10.ts
# As channels in 4K are, only smaller: fifty in a second, ten bits, and after a key picture some that lean on what was before it.
[ -f uhdh.ts ] || $FF -f lavfi -i "testsrc2=s=640x360:r=50" -f lavfi -i "sine=frequency=440:sample_rate=48000" -t 40 -c:v libx265 -preset ultrafast -pix_fmt yuv420p10le -x265-params log-level=error:keyint=50:min-keyint=50:open-gop=1:bframes=4:bitrate=9000:vbv-maxrate=9000:vbv-bufsize=9000 -c:a aac -b:a 128k -ac 2 -f mpegts uhdh.ts
[ -f mpeg2.ts ] || $FF -f lavfi -i testsrc2=s=720x576:r=25 -f lavfi -i sine=440 -t 20 -c:v mpeg2video -g 12 -b:v 3000k -c:a mp2 -b:a 192k -f mpegts mpeg2.ts
[ -f ac3.ts ] || $FF $T $V -c:a ac3 -b:a 192k -f mpegts ac3.ts
[ -f eac3.ts ] || $FF $T $V -c:a eac3 -b:a 192k -f mpegts eac3.ts
# Six channels that are all as loud as they can be: together they're too much for two.
[ -f surround.ts ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i "sine=440:r=48000,volume=17dB,pan=5.1|c0=c0|c1=c0|c2=c0|c3=0*c0|c4=c0|c5=c0" -t 20 $V -c:a ac3 -b:a 448k -f mpegts surround.ts
# Half of all channels have their sound like this: a small core with the highs described beside it, and one that has its second channel described too.
[ -f heaac.ts ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -i "$HERE/samples/he-aac.aac" -t 20 $V -c:a copy -f mpegts heaac.ts
[ -f heaac2.ts ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -i "$HERE/samples/he-aac-v2.aac" -t 20 $V -c:a copy -f mpegts heaac2.ts
# Channels as they really arrive: the sound later than its picture, four seconds lost on the way, and one that plays in a loop.
[ -f late.ts ] || python3 "$R" live.ts late.ts late=1.2
[ -f lost.ts ] || python3 "$R" ac3.ts lost.ts lost=8-12 late=0.4
[ -f loop.ts ] || python3 "$R" ac3.ts loop.ts length=6 late=0.5
# A film with sound in two languages, and three subtitles in two.
printf '1\n00:00:00,500 --> 00:01:50,000\nHello from the subtitles\n' > en.srt
printf '1\n00:00:00,500 --> 00:01:50,000\n[a tone] Hello from the subtitles\n' > sdh.srt
printf '1\n00:00:00,500 --> 00:01:50,000\nΓειά σου από τους υπότιτλους\n' > el.srt
[ -f words.mkv ] || $FF -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=440 -f lavfi -i sine=660 -i en.srt -i sdh.srt -i el.srt -t 120 -map 0:v -map 1:a -map 2:a -map 3 -map 4 -map 5 $V -c:a aac -c:s srt \
  -metadata:s:a:0 language=eng -metadata:s:a:1 language=ell -metadata:s:s:0 language=eng -metadata:s:s:1 language=eng -metadata:s:s:1 title=SDH -metadata:s:s:2 language=ell words.mkv
ls -la
