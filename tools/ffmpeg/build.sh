#!/usr/bin/env bash
# Makes app/src/main/jniLibs/<abi>/libffmpegJNI.so on Linux: FFmpeg's decoders for sound that a TV has none for, and the
# bridge to them from Media3's own FFmpeg module. FFmpeg is used under the LGPL: nothing that needs the GPL is turned on.
# Usage: tools/ffmpeg/build.sh WORK_DIR      (fetches the NDK, FFmpeg and Media3 into it, about 3 GB)
set -euo pipefail
here=$(cd "$(dirname "$0")/../.." && pwd); mkdir -p "$1"; cd "$1"
MEDIA=1.5.1                                              # the same as in app/build.gradle.kts
FFMPEG=573f2b81ebd97da81def2ba762e81b0328547004          # release/6.0
NDK=$PWD/android-ndk-r26b; BIN=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
[ -d "$NDK" ] || { curl -sSLO https://dl.google.com/android/repository/android-ndk-r26b-linux.zip; unzip -q android-ndk-r26b-linux.zip; }
[ -d media ] || git clone -q --depth 1 -b $MEDIA https://github.com/androidx/media.git media
[ -d ffmpeg ] || { git init -q ffmpeg; git -C ffmpeg fetch -q --depth 1 https://github.com/FFmpeg/FFmpeg.git $FFMPEG; git -C ffmpeg checkout -q FETCH_HEAD; }
M=$PWD/media/libraries/decoder_ffmpeg/src/main; ln -sfn "$PWD/ffmpeg" "$M/jni/ffmpeg"
(cd "$M/jni" && ./build_ffmpeg.sh "$M" "$NDK" linux-x86_64 23 mp3 ac3 eac3 dca mlp truehd)
for x in "armeabi-v7a armv7a-linux-androideabi23 -mthumb" "arm64-v8a aarch64-linux-android23 -Wl,-Bsymbolic" "x86 i686-linux-android23" "x86_64 x86_64-linux-android23"; do
  set -- $x; L=ffmpeg/android-libs/$1; to=$here/app/src/main/jniLibs/$1; mkdir -p "$to"
  "$BIN/$2-clang++" -std=c++11 -O2 -fPIC -fvisibility=hidden -ffunction-sections -fdata-sections -shared -static-libstdc++ ${3:-} -I ffmpeg "$M/jni/ffmpeg_jni.cc" \
    -o "$to/libffmpegJNI.so" -Wl,-soname,libffmpegJNI.so "$L/libswresample.a" "$L/libavcodec.a" "$L/libavutil.a" -llog -landroid -lm \
    -Wl,--gc-sections -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384 -Wl,--no-undefined
  "$BIN/llvm-strip" --strip-unneeded "$to/libffmpegJNI.so"; ls -l "$to/libffmpegJNI.so"
done
