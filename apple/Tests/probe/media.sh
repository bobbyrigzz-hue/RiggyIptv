#!/bin/sh
# Films for the probes: media.sh FOLDER. Coloured bars in 8 and 10 bits, and pictures from the shop window that move, with another scene
# after six seconds; in HEVC, as channels have it.
set -e
A="$(cd "$(dirname "$0")" && pwd)/../../Screenshots/art"; mkdir -p "$1"; cd "$1"; FF="ffmpeg -v error -y"
$FF -f lavfi -i "testsrc2=s=640x360:r=25" -t 20 -pix_fmt yuv420p -c:v libx265 -preset ultrafast -x265-params log-level=error:keyint=50 -f mpegts hevc8.ts
$FF -f lavfi -i "testsrc2=s=640x360:r=25" -t 20 -pix_fmt yuv420p10le -c:v libx265 -preset ultrafast -x265-params log-level=error:keyint=50 -f mpegts hevc10.ts
$FF -loop 1 -framerate 25 -t 6 -i "$A/backdrop-1.png" -loop 1 -framerate 25 -t 6 -i "$A/movie-6.png" -f lavfi -i "testsrc2=s=200x120:r=25" -filter_complex \
  "[0]scale=2560:1440:force_original_aspect_ratio=increase,crop=2560:1440,zoompan=z='1+0.003*on':x='on*5':y='on*2':d=1:s=1280x720:fps=25,setsar=1[a];[1]scale=2560:1440:force_original_aspect_ratio=increase,crop=2560:1440,zoompan=z='1.5-0.002*on':x='600-on*4':y='on*3':d=1:s=1280x720:fps=25,setsar=1[b];[a][b]concat=n=2[c];[c][2]overlay=x='mod(t*220,1080)':y='300+200*sin(t*2)':shortest=1" \
  -t 12 -pix_fmt yuv420p10le -c:v libx265 -preset fast -b:v 6M -x265-params log-level=error:keyint=50:min-keyint=50:scenecut=0:open-gop=1:bframes=3:b-pyramid=1:b-adapt=0 -f mpegts scene.ts
# H.264: as in HD, and with two half pictures in each, as many channels still have it.
$FF -f lavfi -i "testsrc2=s=1280x720:r=25" -t 20 -pix_fmt yuv420p -c:v libx264 -preset veryfast -g 50 -b:v 4M -f mpegts avc.ts
$FF -f lavfi -i "testsrc2=s=1280x720:r=50" -t 20 -vf interlace -pix_fmt yuv420p -c:v libx264 -preset veryfast -flags +ilme+ildct -g 50 -b:v 4M -f mpegts avci.ts
$FF -i scene.ts -pix_fmt yuv420p -c:v libx264 -preset veryfast -g 50 -bf 3 -b:v 6M -f mpegts scenea.ts
ls -la
