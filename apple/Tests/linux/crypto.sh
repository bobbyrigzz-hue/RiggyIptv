#!/bin/bash
# The checks that need encryption (a playlist sent from a phone), with Apple's own library for Linux in place of CryptoKit.
set -e
cd "$(dirname "$0")/../.."; D=$(mktemp -d); mkdir -p "$D/Sources/checks"
cat > "$D/Package.swift" <<'S'
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "checks", dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")],
                      targets: [.executableTarget(name: "checks", dependencies: [.product(name: "Crypto", package: "swift-crypto")], swiftSettings: [.unsafeFlags(["-O"])])])
S
cp Shared/Core/*.swift "$D/Sources/checks/"
sed -i 's/^import CryptoKit$/import Crypto/; /^import Security$/d; /^import Compression$/d' "$D"/Sources/checks/*.swift
sed -n '/^import Foundation$/,/^S$/p' Tests/linux/run.sh | sed '/^S$/d; /^enum Insecure/d' > "$D/Sources/checks/apple.swift"
cat >> "$D/Sources/checks/apple.swift" <<'S'
let kSecRandomDefault = 0
func SecRandomCopyBytes(_ r: Int, _ n: Int, _ p: UnsafeMutablePointer<UInt8>) -> Int { for i in 0..<n { p[i] = .random(in: 0...255) }; return 0 }
S
python3 - Tests/main.swift "$D/Sources/checks/main.swift" <<'P'
import sys
s = open(sys.argv[1], encoding='utf-8').read()
i = s.index('// linux: skip'); j = s.index('// linux: go on', i); s = s[:i] + s[j:]
s = s.replace('import Foundation\n', 'import Foundation\nimport Crypto\n', 1).replace('#if canImport(CryptoKit)', '#if true')
open(sys.argv[2], 'w', encoding='utf-8').write(s)
P
cd "$D" && swift build -c release 2>&1 | grep -v "warning:\|^\[" | tail -40 && .build/release/checks
