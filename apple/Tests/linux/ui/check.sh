#!/bin/bash
# Whether the iPhone app compiles, without a Mac: its files against stand-ins for Apple's frameworks (Apple.swift), which only have
# names and types. What passes here nearly always passes on a Mac; pictures and behaviour are for the Mac to show.
# Usage: check.sh [how many lines]
export PATH="$PATH:/opt/swift/usr/bin"; HERE="$(cd "$(dirname "$0")" && pwd)"; A="$HERE/../../.."; D=${UI_BUILD:-$(mktemp -d)}; mkdir -p "$D/m" "$D/s"; rm -f "$D"/s/*.swift
set -o pipefail
if [ ! -f "$D/m/AppleStub.swiftmodule" ] || [ "$HERE/Apple.swift" -nt "$D/m/AppleStub.swiftmodule" ]; then
  swiftc -swift-version 5 -emit-module -module-name AppleStub -parse-as-library -emit-module-path "$D/m/AppleStub.swiftmodule" "$HERE/Apple.swift" > "$D/stub.log" 2>&1 || { grep -E "Apple.swift.*error:" "$D/stub.log" | head -40; exit 1; }
  for m in SwiftUI UIKit AVFoundation AVKit CoreMedia CoreVideo CoreImage CoreMotion MediaPlayer Network UserNotifications UniformTypeIdentifiers Security CryptoKit ImageIO Combine CFNetwork Accelerate MobileVLCKit QuartzCore Compression VideoToolbox BackgroundTasks AppIntents CoreSpotlight MetricKit StoreKit os; do
    echo "@_exported import AppleStub" > "$D/$m.swift"; [ -f "$D/m/$m.swiftmodule" ] || swiftc -emit-module -module-name $m -parse-as-library -I "$D/m" -emit-module-path "$D/m/$m.swiftmodule" "$D/$m.swift" || exit 1
  done
fi
for f in $(find "$A/Shared" "$A/iOS" -name "*.swift"); do
  # On an iPhone, and without what only Objective-C has.
  sed -E -e 's/os\(iOS\)/true/g; s/os\(tvOS\)/false/g; s/targetEnvironment\(simulator\)/false/g; s/canImport\((Libavformat|Libmpv|TVVLCKit)\)/false/g' \
      -e 's/^import CoreImage\.CIFilterBuiltins$/import CoreImage/; s/@objc(\([^)]*\))? ?//g; s/#selector\([^()]*(\([^()]*\))?\)/Selector("")/g; s/@NSApplicationDelegateAdaptor|@UIApplicationDelegateAdaptor/@UIApplicationDelegateAdaptor/' \
      -e 's/^import Foundation$/import Foundation; import FoundationNetworking; import CFNetwork/; s/ as (CFDictionary|CFData|CFURL|CFTypeRef)//g; s/URLSessionConfiguration\.background\(/URLSessionConfiguration.standInBackground(/' "$f" > "$D/s/$(basename "$f")"
done
# How fast the app is can only be measured on a Mac.
{ echo "enum PerfTest { nonisolated(unsafe) static var server: String?; @MainActor static func run(_ m: AppModel) async {} }"; echo "final class Profile: @unchecked Sendable { func start() {}; func stop() -> [String] { [] } }"; grep "^extension Notification.Name" "$A/Shared/UI/PerfTest.swift"; } > "$D/s/PerfTest.swift"; sed -i '1i import Foundation' "$D/s/PerfTest.swift"
# mpv isn't checked; our own engine is, with this machine's FFmpeg.
sed -i '1s/.*/#if false/' "$D/s/MpvPlayer.swift"
sed -i '0,/^import /s//import CFF; import /' "$D/s/SelfTest.swift"
sed -i -E -e 's/^import Lib.*$/import CFF/; s/UnsafeMutablePointer<SwsContext>/OpaquePointer/g; s/Int32\(SWS_BILINEAR.rawValue\)/SWS_BILINEAR/; s/attrs as CFDictionary/attrs/' \
  -e 's/UnsafeRawPointer\(frame.pointee.extended_data\).assumingMemoryBound/UnsafeMutableRawPointer(frame.pointee.extended_data!).assumingMemoryBound/' "$D/s/RiggyEngine.swift"
sed -i -E 's/^( *attributes = ).* as \[CFString: Any\]$/\1NSDictionary()/' "$D/s/PhoneDecoder.swift"
# As it's tested, and as people get it.
all=0
python3 "$HERE/imports.py" "$A" || all=1
for kind in -DDEBUG -DRELEASE; do
  swiftc -swift-version 5 -wmo -typecheck $kind -I "$HERE/../engine" -Xcc -I"$A/iOS/Engine" -module-name RiggyIPTV -I "$D/m" "$D"/s/*.swift > "$D/ui$kind.log" 2>&1 || all=1
  grep -E "error:" "$D/ui$kind.log" | grep "^/" | sed "s#$D/s/##" | sort -u | head -${1:-60}
  echo "$(grep -E "error:" "$D/ui$kind.log" | grep "^/" | sort -u | wc -l) errors (${kind#-D})"
done
exit $all
