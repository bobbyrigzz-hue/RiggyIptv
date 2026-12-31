#!/bin/bash
# Builds the version that's in the App Store for the simulator, with something in it that fills it as its users did (Seed.swift), so that
# the new one can be installed over it. From the repository's top folder, on a Mac, after the new one: its libraries are taken again.
# Which one that is, Apple says: curl "https://itunes.apple.com/lookup?bundleId=com.riggyiptv.app"
# Usage: old.sh COMMIT OUT.app
set -e
commit=$1; out=$2; new=$(pwd); d=/tmp/old
within() { perl -e 'alarm shift; exec @ARGV' "$@"; }
within 300 git fetch -q --depth 1 origin "$commit"
git worktree add -f --detach "$d" FETCH_HEAD > /dev/null
cp "$new/apple/Tests/update/Seed.swift" "$d/apple/Shared/UI/DemoMode.swift"
cp "$new/apple/Shared/UI/Belongings.swift" "$d/apple/Shared/UI/Belongings.swift"
# (What only versions from 2.0 on can do, see there.)
if grep -q "func hold(" "$d/apple/Shared/Data/Downloads.swift"; then perl -pi -e 's|^(\s*)//2 |$1|' "$d/apple/Shared/UI/DemoMode.swift"; fi
# Where the simulator has no Keychain for it, the key is kept as the new one does then (see SecureStore.swift).
python3 - "$d/apple/Shared/Data/SecureStore.swift" <<'P'
import sys
f = sys.argv[1]; s = open(f, encoding="utf-8").read()
if "simulator-key" in s: sys.exit()
a = "        let newKey = SymmetricKey(size: .bits256)\n        let raw = newKey.withUnsafeBytes { Data($0) }\n"
assert s.count(a) == 1
s = s.replace(a, '        if let d = defaults.data(forKey: "simulator-key") { return SymmetricKey(data: d) }\n' + a + '        defaults.set(raw, forKey: "simulator-key")\n')
open(f, "w", encoding="utf-8").write(s)
P
# Built for a phone as a whole it needn't say in each file what it uses; for the simulator it has to.
for f in RiggyEngine PlayerView; do perl -0pi -e 's/^import AVFoundation$/import AVFoundation\nimport AVKit/m unless /^import AVKit$/m; s/^import SwiftUI$/import SwiftUI\nimport AVKit/m unless /^import AVKit$/m' "$d/apple/Shared/Player/$f.swift"; done
cp "$new/apple/Podfile" "$d/apple/Podfile"; cp "$new/apple/Podfile.lock" "$d/apple/Podfile.lock"; cp -R "$new/apple/Pods" "$d/apple/Pods"
cd "$d/apple"
grep MARKETING_VERSION project.yml
within 120 ~/tools/xcodegen/bin/xcodegen generate
export RIGGY_IOS_ONLY=1
within 240 pod install > /tmp/podold.log 2>&1 || within 600 pod install --repo-update > /tmp/podold.log 2>&1 || { tail -30 /tmp/podold.log; exit 1; }
xcodebuild -workspace RiggyIPTV.xcworkspace -scheme RiggyIPTV-iOS -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ddold -clonedSourcePackagesDirPath /tmp/spm \
  ARCHS=$(uname -m) CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=YES AD_HOC_CODE_SIGNING_ALLOWED=YES SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule GCC_OPTIMIZATION_LEVEL=2 build > /tmp/simold.log 2>&1 || true
grep -q "BUILD SUCCEEDED" /tmp/simold.log || { grep -E -A4 "error:" /tmp/simold.log | head -200; tail -5 /tmp/simold.log; exit 1; }
mkdir -p "$(dirname "$out")"; rm -rf "$out"; cp -R /tmp/ddold/Build/Products/Debug-iphonesimulator/RiggyIPTV.app "$out"
/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$out/Info.plist"
codesign -dv --entitlements - "$out" 2>&1 | head -20 || true
