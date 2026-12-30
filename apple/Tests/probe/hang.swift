// What Apple's decoder does with pictures in HEVC that came damaged: whether it says so, goes on, or never comes back; and what helps then.
// Compiled together with units.swift, Shared/Core/Hevc.swift and Shared/Player/PhoneDecoder.swift (probe-mac.yml). Arguments: "ours" or
// "theirs" (FFmpeg's way, which spoils it for whatever comes after in the same process), and the .ts files.
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

setvbuf(stdout, nil, _IOLBF, 0)
enum Way: String { case on = "all are given, and it goes on after an error", all = "all are given, and after an error it waits for the next key picture", without = "damaged ones are left out", wait = "after a damaged one it waits for the next key picture", anew = "the same with a new decoder each time" }

PhoneDecoder.patience = 3
/// The way our engine does it.
func own(_ units: [Unit], _ way: Way) {
    var sets = Hevc.Sets(), dec: PhoneDecoder?, number = 0, made = 0, worst = 0.0, hangs = 0, errors: [Int32: Int] = [:], waits = true, leaning = true, given = 0, first = 0.0, news = 0, spared = 0
    let from = now()
    for u in units {
        let l = looked(u); number += 1
        if !u.hurt || !sets.isComplete { for r in l.sets { sets.take(Array(u.d[r])) } }
        if u.hurt, way != .all, way != .on { if way == .without { continue }; waits = true; continue }
        if waits { guard l.isKey else { continue }; waits = false; leaning = false; if way == .anew { dec?.leave(wait: 0.5); dec = nil } } else if l.isKey { leaning = true }
        if l.isAside, !leaning { continue }
        if dec == nil { dec = PhoneDecoder(sets); news += 1; if dec == nil { print("   no decoder for it"); return } }
        guard let d = dec else { return }
        let t = now()
        _ = u.d.withUnsafeBufferPointer { d.give($0.baseAddress!, l, at: u.at, hurt: u.hurt) }; given += 1
        var gone = false
        repeat {
            for m in d.take(wait: 0.005) {
                if m.picture != nil { made += 1; if made == 1 { first = now() - t } } else {
                    errors[m.error, default: 0] += 1; if m.spare { spared += 1 }
                    // Whatever others need: it begins again with the next key picture.
                    if way != .on, !m.spare { waits = true }
                }
            }
            if d.isStuck { gone = true; break }
        } while d.underWay >= 4
        if gone {
            hangs += 1; print(String(format: "   HANGS at picture %d (kind %d%@), after %d were made", number, l.kind, u.hurt ? ", damaged" : "", made))
            let a = now(); d.leave(wait: 1); print(String(format: "   left behind after %.2f s", now() - a)); dec = nil; waits = true
            if hangs >= 4 { break }
        } else { worst = max(worst, now() - t) }
    }
    if let d = dec { let t = now(); while d.underWay > 0, now() - t < 4 { for m in d.take(wait: 0.01) { if m.picture != nil { made += 1 } else { errors[m.error, default: 0] += 1 } } }; d.leave(wait: 1) }
    print(String(format: "   %d of %d were given, %d made, %d decoders, %d hangs, the first took %.0f ms, the slowest %.0f ms, %.1f ms each, %d of its errors with pictures that aren't needed, errors ", given, units.count, made, news, hangs, first * 1000, worst * 1000, (now() - from) / Double(max(1, given)) * 1000, spared), errors)
}

/// The way FFmpeg does it: one after another, with everything that came in with it.
func theirs(_ units: [Unit]) {
    var sets = Hevc.Sets(); for u in units.prefix(3) { for r in looked(u).sets { sets.take(Array(u.d[r])) } }
    final class State: @unchecked Sendable { let lock = NSLock(); var at = 0, since = now(), over = false, made = 0, errors: [Int32: Int] = [:]; var session: VTDecompressionSession? }
    let s = State(), all = sets.inOrder
    var format: CMFormatDescription?
    let j = all.flatMap { $0 }
    j.withUnsafeBufferPointer { b in
        var p = b.baseAddress!, w: [UnsafePointer<UInt8>] = []; for a in all { w.append(p); p += a.count }
        CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: all.count, parameterSetPointers: w, parameterSetSizes: all.map(\.count), nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &format)
    }
    guard let format else { print("   no format"); return }
    let t = Thread {
        func fresh() -> VTDecompressionSession? { var x: VTDecompressionSession?; VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &x); return x }
        var x = fresh()
        for (i, u) in units.enumerated() {
            s.lock.lock(); s.at = i; s.since = now(); s.session = x; s.lock.unlock()
            guard let y = x else { break }
            var bytes: [UInt8] = []
            let parts = u.d.withUnsafeBufferPointer { Hevc.parts($0.baseAddress!, u.d.count, lengthSize: 0) }
            for r in parts where u.d[r.lowerBound] >> 1 & 63 < 35 {
                for k in [24, 16, 8, 0] { bytes.append(UInt8(r.count >> k & 255)) }
                bytes += u.d[r]
            }
            var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = bytes.count
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            guard size > 0, let block else { continue }
            CMBlockBufferReplaceDataBytes(with: bytes, blockBuffer: block, offsetIntoDestination: 0, dataLength: size)
            CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
            guard let sample else { continue }
            var e: OSStatus = -1, got = false
            let r = VTDecompressionSessionDecodeFrame(y, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { st, _, p, _, _ in e = st; got = p != nil }
            VTDecompressionSessionWaitForAsynchronousFrames(y)
            s.lock.lock(); if got { s.made += 1 } else { s.errors[r != noErr ? r : e, default: 0] += 1 }; s.lock.unlock()
            // It begins anew after every error, wherever that is.
            if !got, e != -17694 { VTDecompressionSessionInvalidate(y); x = fresh() }
        }
        s.lock.lock(); s.over = true; s.lock.unlock()
    }
    t.start()
    while true {
        usleep(50_000)
        s.lock.lock(); let over = s.over, since = s.since, at = s.at, made = s.made, errors = s.errors, session = s.session; s.lock.unlock()
        if over { print("   \(units.count) were given, \(made) made, errors \(errors)"); return }
        if now() - since > 4 {
            print("   HANGS at picture \(at)\(units[at].hurt ? ", damaged" : ""), after \(made) were made, errors \(errors)")
            let back = Thread { let a = now(); if let session { VTDecompressionSessionInvalidate(session) }; print(String(format: "   letting go of it took %.2f s", now() - a)) }
            back.start(); sleep(3)
            s.lock.lock(); print("   and after that it \(s.at != at || s.over ? "came back" : "is still away")"); s.lock.unlock()
            return
        }
    }
}

let ours = CommandLine.arguments[1] == "ours"
for path in CommandLine.arguments.dropFirst(2) {
    print("=== \(path.split(separator: "/").last ?? ""), \(ours ? "our way" : "FFmpeg's way")")
    let whole = pictures(path)
    print("-- \(whole.count) pictures, none damaged"); ours ? own(whole, .on) : theirs(whole)
    for (lose, seed, spoil) in [(0.0005, UInt64(1), false), (0.004, 2, false), (0.004, 3, true), (0.004, 4, true)] {
        let u = pictures(path, lose: lose, seed: seed, spoil: spoil)
        print("-- \(u.filter(\.hurt).count) of \(u.count) damaged\(spoil ? ", with something else in them" : "")")
        if !ours { theirs(u); break }
        for w in [Way.on, .all, .without, .wait, .anew] { print("   \(w.rawValue):"); own(u, w) }
    }
}
print("done")
