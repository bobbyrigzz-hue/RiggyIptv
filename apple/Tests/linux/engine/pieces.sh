#!/bin/sh
# Films as HLS the way the large stations have it, for run.sh: pieces.sh MEDIA_DIR. Pieces of MP4, two qualities, and the sound beside them in
# two languages; and one in HEVC.
set -e; mkdir -p "$1/files"; cd "$1/files"; FF="ffmpeg -nostdin -v error -y"
if [ ! -f beside/master.m3u8 ]; then
  mkdir -p beside; (cd beside
  $FF -f lavfi -i testsrc2=s=640x360:r=25 -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i sine=440:r=48000 -f lavfi -i sine=660:r=48000 -t 60 -map 0 -map 1 -map 2 -map 3 \
    -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 50 -b:v:0 600k -b:v:1 2500k -c:a aac -b:a 96k -f hls -hls_time 4 -hls_playlist_type vod -hls_segment_type fmp4 -hls_fmp4_init_filename init-%v.mp4 \
    -master_pl_name master.m3u8 -var_stream_map "v:0,agroup:snd,name:v0 v:1,agroup:snd,name:v1 a:0,agroup:snd,language:en,default:yes,name:a0 a:1,agroup:snd,language:el,name:a1" -hls_segment_filename "%v/%d.m4s" %v/list.m3u8)
fi
if [ ! -f hevc/master.m3u8 ]; then
  mkdir -p hevc; (cd hevc
  $FF -f lavfi -i testsrc2=s=640x360:r=25 -f lavfi -i sine=440:r=48000 -t 60 -map 0 -map 1 -c:v libx265 -preset ultrafast -pix_fmt yuv420p -tag:v hvc1 -x265-params log-level=error:keyint=50 -c:a aac -b:a 96k \
    -f hls -hls_time 4 -hls_playlist_type vod -hls_segment_type fmp4 -master_pl_name master.m3u8 -hls_segment_filename "%d.m4s" list.m3u8)
fi
