#!/bin/bash
# Our own player engine on Linux against the pretend provider: run.sh MEDIA_DIR [part of a test's name], or run.sh MEDIA_DIR monkey SEED SECONDS
# Needs Swift, and FFmpeg 6 with its headers (libavformat-dev, libswresample-dev, libswscale-dev), or FFMPEG=DIR: the one that the app has
# (9.0.2), built for this machine with shared libraries. What's about servers and certificates only shows with that one.
set -e; export PATH="$PATH:/opt/swift/usr/bin"
HERE="$(cd "$(dirname "$0")" && pwd)"; A="$HERE/../../.."; D=${ENGINE_BUILD:-$(mktemp -d)}; mkdir -p "$D/s"; rm -f "$D"/s/*
cp "$A"/Shared/Core/{SoundLine,ClockRule,PictureRule,Dolby,Evener,Details,Languages,Hevc,Logbook,HlsList}.swift "$A/Shared/Player/Living.swift" "$HERE"/{shim,phone,main}.swift "$D/s/"
sed -e '1s/.*/#if true/' -e '/^import \(Core\|Video\)/d' "$A/Shared/Player/PhoneDecoder.swift" > "$D/s/PhoneDecoder.swift"
# This FFmpeg keeps its scaler to itself, and has its settings as plain numbers.
if [ -n "$FFMPEG" ]; then SIX=(-e ''); else SIX=(-e 's/UnsafeMutablePointer<SwsContext>/OpaquePointer/g' -e 's/Int32(SWS_BILINEAR.rawValue)/SWS_BILINEAR/'); fi
sed -e '1s/.*/#if true/' -e '/^import os$/d' -e '/^import \(UIKit\|AV\|CoreMedia\|CoreVideo\|Lib\)/d' -e 's/^import Foundation$/import Foundation\n#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\nimport CFF/' \
    "${SIX[@]}" -e 's/attrs as CFDictionary/attrs/' \
    -e 's/UnsafeRawPointer(frame.pointee.extended_data).assumingMemoryBound/UnsafeMutableRawPointer(frame.pointee.extended_data!).assumingMemoryBound/' "$A/Shared/Player/RiggyEngine.swift" > "$D/s/RiggyEngine.swift"
# ENGINE_SANITIZE=thread (or address): two threads at the same thing (or memory that isn't its own) is told.
S=${ENGINE_SANITIZE:+-sanitize=$ENGINE_SANITIZE}; C=${ENGINE_SANITIZE:+-fsanitize=$ENGINE_SANITIZE -g}; F=${FFMPEG:+-I$FFMPEG/include}
clang -O2 $C $F -c "$A/iOS/Engine/riggy_io.c" -o "$D/riggy_io.o"; clang -O2 $C $F -c "$HERE/cut.c" -o "$D/cut.o"
swiftc -O $S -DDEBUG -swift-version 5 ${FFMPEG:+-module-cache-path $D/modules -Xcc -I$FFMPEG/include -L$FFMPEG/lib -Xlinker -rpath -Xlinker $FFMPEG/lib} -I "$HERE" -Xcc -I"$A/iOS/Engine" "$D"/s/*.swift "$D/riggy_io.o" "$D/cut.o" -lm -o "$D/engine" > "$D/build.log" 2>&1 || { grep -A4 "error:" "$D/build.log" || tail -20 "$D/build.log"; exit 1; }
[ -n "$1" ] || exit 0
# ENGINE_PORT: for two at the same time.
W=${ENGINE_PORT:-8799}; python3 "$A/Tests/engine/mock_provider.py" $W "$1" > "$D/provider.log" 2>&1 & P=$!; trap "kill $P" EXIT; sleep 1.5
MEDIA="$1" "$D/engine" http://127.0.0.1:${ENGINE_PORT:-8799} "${@:2}"
