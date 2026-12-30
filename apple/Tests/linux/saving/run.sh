#!/bin/bash
# The downloads (Shared/Data/Downloads.swift) on Linux, with a pretend iPhone around them and the pretend provider: run.sh MEDIA_DIR [part of a test's name]
set -e; export PATH="$PATH:/opt/swift/usr/bin"
HERE="$(cd "$(dirname "$0")" && pwd)"; A="$HERE/../../.."; D=${SAVE_BUILD:-$(mktemp -d)}; mkdir -p "$D/s" "$D/home"; rm -rf "$D"/s/*
cp "$A"/Shared/Core/*.swift "$A/Shared/Data/Fetcher.swift" "$HERE/phone.swift" "$HERE/main.swift" "$D/s/"; rm "$D/s/Pairing.swift"
sed -i '/^import CryptoKit$/d; /^import Security$/d; /^import Compression$/d' "$D"/s/*.swift
sed -n "/^cat > .*apple.swift.* <<'S'\$/,/^S\$/p" "$HERE/../run.sh" | sed '1d;$d' > "$D/s/apple.swift"
sed -E -e 's/os\(iOS\)/true/g; s/URLSessionDownloadDelegate/PhoneDelegate/g; s/URLSessionConfiguration/PhoneConfiguration/g; s/URLSession(Download)?Task\b/PhoneTask/g; s/\bURLSession\b/PhoneSession/g' \
    -e 's/^import (Network|UIKit|UserNotifications|BackgroundTasks)$//; s/^import Foundation$/import Foundation; import FoundationNetworking/; s/private override init\(\)/override init()/; s/private var own:/var own:/' \
    -e 's/\.responsiveData/.default/g' "$A/Shared/Data/Downloads.swift" > "$D/s/Downloads.swift"
sed -E -e 's/os\(iOS\)/true/g; s/^import (UIKit|BackgroundTasks)$//; s/\(Bundle\.main\.object.*contains\(Self\.id\) == true/true/; s/private var task: BGTask\?/var task: BGTask?/' "$A/Shared/Data/Continued.swift" > "$D/s/Continued.swift"
swiftc -O -DDEBUG -swift-version 5 "$D"/s/*.swift -o "$D/saving" > "$D/build.log" 2>&1 || { grep -A4 "error:" "$D/build.log" | head -80; exit 1; }
W=${SAVE_PORT:-8831}; python3 "$A/Tests/engine/mock_provider.py" $W "$1" > "$D/provider.log" 2>&1 & P=$!; trap "kill $P" EXIT; sleep 1
HOME="$D/home" XDG_DATA_HOME="$D/home/data" "$D/saving" http://127.0.0.1:$W "$1" "${@:2}"
