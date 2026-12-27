#!/bin/bash
# The rules of Shared/Core with Linux's Swift: a compile and most of the checks in a minute, without a Mac.
# What only Apple has (unpacking, encryption) is left out here and checked on the Mac.
set -e
cd "$(dirname "$0")/../.."; D=$(mktemp -d)
cp Shared/Core/*.swift "$D"; rm "$D/Pairing.swift"
sed -i 's/^import Compression$/#if canImport(FoundationXML)\nimport FoundationXML\n#endif/' "$D/Epg.swift"
sed -i '/^import CryptoKit$/d; /^import Security$/d' "$D"/*.swift
cat > "$D/apple.swift" <<'S'
import Foundation
enum Insecure { enum SHA1 { static func hash(data: Data) -> [UInt8] { (0..<20).map { n in data.reduce(UInt64(14_695_981_039_346_656_037) &+ UInt64(n)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }.map { UInt8(truncatingIfNeeded: $0 >> 32) } } } }
struct compression_stream { var dst_ptr: UnsafeMutablePointer<UInt8>, dst_size: Int, src_ptr: UnsafePointer<UInt8>, src_size: Int }
struct Flag { let rawValue: Int32 }
let COMPRESSION_STREAM_DECODE = 1, COMPRESSION_ZLIB = 1, COMPRESSION_STATUS_ERROR = -1, COMPRESSION_STATUS_OK = 0, COMPRESSION_STREAM_FINALIZE = Flag(rawValue: 1)
func compression_stream_init(_ s: UnsafeMutablePointer<compression_stream>, _ a: Int, _ b: Int) -> Int { COMPRESSION_STATUS_ERROR }
func compression_stream_process(_ s: UnsafeMutablePointer<compression_stream>, _ f: Int32) -> Int { COMPRESSION_STATUS_ERROR }
func CFBooleanGetTypeID() -> Int { 1 }
func CFGetTypeID(_ n: NSNumber) -> Int { ["c", "B"].contains(String(cString: n.objCType)) ? 1 : 0 }
func compression_stream_destroy(_ s: UnsafeMutablePointer<compression_stream>) {}
S
python3 - Tests/main.swift "$D/main.swift" <<'P'
import sys
s = open(sys.argv[1], encoding='utf-8').read()
def cut(a, b, new=''):
    global s
    i = s.index(a); j = s.index(b, i); s = s[:i] + new + s[j:]
cut('let gz = tmp', 'let epg = try!', 'let unz = xmlFile\n')
cut('// MARK: pairing', '// Names taken apart')
open(sys.argv[2], 'w', encoding='utf-8').write(s)
P
swiftc -O "$D"/*.swift -o "$D/checks"
"$D/checks"
