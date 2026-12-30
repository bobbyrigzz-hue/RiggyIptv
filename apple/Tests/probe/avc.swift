// The same question as in hang.swift for H.264, which most channels in HD have: one after another, as FFmpeg asks for them ("theirs"), or
// a few at a time without waiting ("ours"). Arguments: "ours" or "theirs", and the .ts files.
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

setvbuf(stdout, nil, _IOLBF, 0)
final class State: @unchecked Sendable {
    let lock = NSLock(); var at = -1, since = now(), out = 0, made = 0, over = false, errors: [Int32: Int] = [:], tail: [String] = []
    func read<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
}
func go(_ units: [Unit], wait: Bool) {
    var sets: [[UInt8]] = []
    for u in units.prefix(60) where sets.count < 2 {
        for r in (u.d.withUnsafeBufferPointer { Hevc.parts($0.baseAddress!, u.d.count, lengthSize: 0) }) where [7, 8].contains(u.d[r.lowerBound] & 31) { if !sets.contains(where: { $0[0] & 31 == u.d[r.lowerBound] & 31 }) { sets.append(Array(u.d[r])) } }
    }
    guard sets.count == 2 else { print("   no description"); return }
    var format: CMFormatDescription?
    let j = sets.flatMap { $0 }, first = sets[0].count
    j.withUnsafeBufferPointer { b in
        let w: [UnsafePointer<UInt8>] = [b.baseAddress!, b.baseAddress! + first]
        _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2, parameterSetPointers: w, parameterSetSizes: sets.map(\.count), nalUnitHeaderLength: 4, formatDescriptionOut: &format)
    }
    guard let format else { print("   no format"); return }
    let s = State()
    let t = Thread {
        var x: VTDecompressionSession?
        func fresh() { x = nil; let e = VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &x); if e != noErr { print("   no decoder: \(e)") } }
        fresh()
        for (i, u) in units.enumerated() {
            s.read { s.at = i; s.since = now() }
            guard let y = x else { break }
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
            return
        }
    }
}
let wait = CommandLine.arguments[1] == "theirs"
for path in CommandLine.arguments.dropFirst(2) {
    print("=== \(path.split(separator: "/").last ?? ""), \(wait ? "FFmpeg's way" : "our way")")
    go(pictures(path), wait: wait)
    for (lose, seed) in [(0.0005, UInt64(1)), (0.004, 2)] {
        let u = pictures(path, lose: lose, seed: seed)
        print("-- \(u.filter(\.hurt).count) of \(u.count) damaged"); go(u, wait: wait)
    }
}
print("done")
