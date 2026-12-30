// The same question as in hang.swift for H.264, which most channels in HD have: one after another, as FFmpeg asks for them ("theirs"), or
// a few at a time without waiting ("ours"). "left": FFmpeg's way, but the damaged ones aren't given at all; how far those after them are
// from what they should be. Arguments: "ours", "theirs" or "left", and the .ts files.
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

setvbuf(stdout, nil, _IOLBF, 0)
final class State: @unchecked Sendable {
    var pictures: [Int: (w: Int, h: Int, d: [UInt8])] = [:]
    let lock = NSLock(); var at = -1, since = now(), out = 0, made = 0, over = false, errors: [Int32: Int] = [:], tail: [String] = []
    func read<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
}
@discardableResult func go(_ units: [Unit], wait: Bool, look: Bool = false, without: Bool = false) -> [Int: (w: Int, h: Int, d: [UInt8])] {
    var sets: [[UInt8]] = []
    for u in units.prefix(60) where sets.count < 2 {
        for r in (u.d.withUnsafeBufferPointer { Hevc.parts($0.baseAddress!, u.d.count, lengthSize: 0) }) where [7, 8].contains(u.d[r.lowerBound] & 31) { if !sets.contains(where: { $0[0] & 31 == u.d[r.lowerBound] & 31 }) { sets.append(Array(u.d[r])) } }
    }
    guard sets.count == 2 else { print("   no description"); return [:] }
    var format: CMFormatDescription?
    let j = sets.flatMap { $0 }, first = sets[0].count
    j.withUnsafeBufferPointer { b in
        let w: [UnsafePointer<UInt8>] = [b.baseAddress!, b.baseAddress! + first]
        _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2, parameterSetPointers: w, parameterSetSizes: sets.map(\.count), nalUnitHeaderLength: 4, formatDescriptionOut: &format)
    }
    guard let format else { print("   no format"); return [:] }
    let s = State()
    let t = Thread {
        var x: VTDecompressionSession?
        func fresh() { x = nil; let e = VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &x); if e != noErr { print("   no decoder: \(e)") } }
        fresh()
        for (i, u) in units.enumerated() {
            s.read { s.at = i; s.since = now() }
            guard let y = x else { break }
            if without, u.hurt { s.read { s.out += 1 }; continue }
            var bytes: [UInt8] = []
            let parts = u.d.withUnsafeBufferPointer { Hevc.parts($0.baseAddress!, u.d.count, lengthSize: 0) }
            for r in parts where (1...5).contains(u.d[r.lowerBound] & 31) {
                for k in [24, 16, 8, 0] { bytes.append(UInt8(r.count >> k & 255)) }
                bytes += u.d[r]
            }
            var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = bytes.count
            guard size > 0 else { continue }
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            guard let block else { continue }
            CMBlockBufferReplaceDataBytes(with: bytes, blockBuffer: block, offsetIntoDestination: 0, dataLength: size)
            CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
            guard let sample else { continue }
            var failed = false
            let e = VTDecompressionSessionDecodeFrame(y, sampleBuffer: sample, flags: wait ? [] : ._EnableAsynchronousDecompression, infoFlagsOut: nil) { st, _, p, _, _ in
                s.read { s.out += 1; if p != nil { s.made += 1 } else { s.errors[st, default: 0] += 1; if s.tail.count < 12 { s.tail.append("\(i)\(u.hurt ? "!" : ""):\(st)") } } }
                if p == nil { failed = true }
                if look, let p { let b = bright(p); s.read { s.pictures[i] = b } }
            }
            if e != noErr { s.read { s.out += 1; s.errors[e, default: 0] += 1 } }
            if wait {
                VTDecompressionSessionWaitForAsynchronousFrames(y)
                // It begins anew after every error, wherever that is.
                if failed || e != noErr { VTDecompressionSessionInvalidate(y); fresh() }
            } else { while s.read({ i + 1 - s.out >= 4 }), now() - s.read({ s.since }) < 4 { usleep(1000) } }
        }
        if let y = x { VTDecompressionSessionWaitForAsynchronousFrames(y) }
        s.read { s.over = true }
    }
    t.start()
    while true {
        usleep(20_000)
        let (over, since, at) = s.read { (s.over, s.since, s.at) }
        if over || now() - since > 5 {
            s.read { print("   \(over ? "" : "HANGS at picture \(at)\(units[at].hurt ? ", damaged" : ""), ")\(units.count) pictures, \(s.made) made, errors \(s.errors), the first: \(s.tail.joined(separator: " "))") }
            return s.read { s.pictures }
        }
    }
}
let way = CommandLine.arguments[1], wait = way != "ours"
if way == "left" {
    for path in CommandLine.arguments.dropFirst(2) {
        print("=== \(path.split(separator: "/").last ?? ""), FFmpeg's way, the damaged ones are left out")
        let right = go(pictures(path), wait: true, look: true)
        for hit in [[104], [101], [100], [150]] as [Set<Int>] {
            let u = pictures(path, hit: hit), n = hit.first!
            for without in [false, true] {
                print("-- picture \(n) damaged\(without ? " and left out" : "")"); let got = go(u, wait: true, look: true, without: without)
                print("   how far from what it should be: " + (n - 2..<n + 56).map { i in right[i].flatMap { a in got[i].map { String(format: "%.1f", distance(a.d, $0.d)) } } ?? "--" }.joined(separator: " "))
                for k in [6, 30] { if let a = right[n + k], let b = got[n + k], let folder = ProcessInfo.processInfo.environment["PICTURES"] { let name = "avc\(n)\(without ? "-left" : "")-\(k)"; keep(a, name + "-right", in: folder); keep(b, name + "-shown", in: folder) } }
            }
        }
        for (lose, seed) in [(0.0005, UInt64(1)), (0.004, 2)] { let u = pictures(path, lose: lose, seed: seed); print("-- \(u.filter(\.hurt).count) of \(u.count) damaged and left out"); go(u, wait: true, without: true) }
    }
    print("done"); exit(0)
}
for path in CommandLine.arguments.dropFirst(2) {
    print("=== \(path.split(separator: "/").last ?? ""), \(wait ? "FFmpeg's way" : "our way")")
    go(pictures(path), wait: wait)
    for (lose, seed) in [(0.0005, UInt64(1)), (0.004, 2)] {
        let u = pictures(path, lose: lose, seed: seed)
        print("-- \(u.filter(\.hurt).count) of \(u.count) damaged"); go(u, wait: wait)
    }
}
print("done")
