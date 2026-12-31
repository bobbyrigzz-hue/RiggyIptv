#!/bin/bash
# The downloader (Shared/Data/Fetcher.swift) on Linux against the pretend provider: run.sh MEDIA_DIR [part of a test's name]
set -e; export PATH="$PATH:/opt/swift/usr/bin"
HERE="$(cd "$(dirname "$0")" && pwd)"; A="$HERE/../../.."; D=${FETCH_BUILD:-$(mktemp -d)}; mkdir -p "$D/s"; rm -f "$D"/s/*
cp "$A/Shared/Core/Pieces.swift" "$A/Shared/Core/Checkup.swift" "$A/Shared/Data/Prober.swift" "$A/Shared/Data/Fetcher.swift" "$HERE/main.swift" "$D/s/"
swiftc -O -swift-version 5 "$D"/s/*.swift -o "$D/fetch" > "$D/build.log" 2>&1 || { grep -A4 "error:" "$D/build.log"; exit 1; }
grep "warning:" "$D/build.log" | grep -v "main.swift" || true
W=${FETCH_PORT:-8821}; python3 "$A/Tests/engine/mock_provider.py" $W "$1" > "$D/provider.log" 2>&1 & P=$!; trap "kill $P" EXIT; sleep 1
"$D/fetch" http://127.0.0.1:$W "$1" "${@:2}"
