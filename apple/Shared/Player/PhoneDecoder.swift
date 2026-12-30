#if canImport(VideoToolbox)
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// The phone's own decoder for pictures in HEVC, spoken to directly.
///
/// FFmpeg knows a way to it as well, and that's what the others go by. But it hands over one picture and waits until that's done, for
/// each of them, and at the first one that came damaged Apple's decoder never comes back from that (Tests/probe/hang.swift): the picture
/// stands still for good. Asked not to wait, it says that it couldn't make that one, and goes on with the next. So here a thread of its
/// own hands them over, a few at a time, which is faster as well. Nobody waits for that thread: whoever wants pictures looks at how long
/// there has been no answer, and leaves it behind.
final class PhoneDecoder: @unchecked Sendable {
    /// What became of a picture: itself, or why there's none. `spare`: the others can do without it; `key`: they all go back to it;
    /// `hurt`: a part of it was lost on its way.
    struct Made { let number: Int, at: Double, spare: Bool, key: Bool, hurt: Bool; let picture: CVPixelBuffer?; let error: Int32 }
    /// Something's wrong with the decoder itself, not with what it was given.
    static func isGone(_ e: Int32) -> Bool { [kVTInvalidSessionErr, kVTVideoDecoderMalfunctionErr, kVTVideoDecoderNotAvailableNowErr, kVTCouldNotCreateInstanceErr, kVTVideoDecoderUnsupportedDataFormatErr].contains(e) }

    /// It doesn't know this kind of picture.
    static func isStrange(_ e: Int32) -> Bool { e == kVTVideoDecoderUnsupportedDataFormatErr || e == kVTCouldNotFindVideoDecoderErr }
    /// It isn't there at the moment, and may be again soon.
    static func isTaken(_ e: Int32) -> Bool { [kVTInvalidSessionErr, kVTVideoDecoderNotAvailableNowErr, kVTCouldNotCreateInstanceErr].contains(e) }

    private struct Job { let number: Int, at: Double, spare: Bool, key: Bool, light: Hevc.Light; let sample: CMSampleBuffer; let format: CMVideoFormatDescription }
    private let cond = NSCondition()
    private var jobs: [Job] = [], done: [Int: Made] = [:]
    /// The next one that's given, and the next one to come out: they come out in the order in which they were given.
    private var next = 0, first = 0
    /// Those that Apple has, those of them that came damaged, and since when the first of them could have come back.
    private var there: Set<Int> = [], hurt: Set<Int> = [], quiet = 0.0, answered = false
    private var closing = false, ended = false, pace = 0.0
    /// Its thread is with Apple at the moment.
    private var inside = false
    /// When it was last asked whether it's stuck, and that it was, and was given up.
    private var asked = 0.0, givenUp = false
    private var format: CMVideoFormatDescription
    private let attributes: CFDictionary

    private(set) var sets: Hevc.Sets, shape: Hevc.Shape

    /// Nil for a kind that it doesn't know.
    init?(_ sets: Hevc.Sets) {
        guard sets.isComplete, let shape = sets.shape, let format = Self.format(sets), let formats = Self.formats(shape) else { return nil }
        self.sets = sets; self.shape = shape; self.format = format
        attributes = [kCVPixelBufferPixelFormatTypeKey: formats, kCVPixelBufferIOSurfacePropertiesKey: [:] as [CFString: Any]] as [CFString: Any] as CFDictionary
        let t = Thread { [self] in work() }
        t.name = "RiggyEngine.decoder"; t.qualityOfService = .userInitiated
        t.start()
    }

    /// What's said about their light beside the pictures, from the next one on.
    var light = Hevc.Light()
    private static func dress(_ p: CVPixelBuffer, _ l: Hevc.Light) {
        if l.isEmpty { return }
        if let c = l.curve, c == 18 || c == 16 { CVBufferSetAttachment(p, kCVImageBufferTransferFunctionKey, c == 18 ? kCVImageBufferTransferFunction_ITU_R_2100_HLG : kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ, .shouldPropagate) }
        if let s = l.screen { CVBufferSetAttachment(p, kCVImageBufferMasteringDisplayColorVolumeKey, Data(s) as CFData, .shouldPropagate) }
        if let s = l.level { CVBufferSetAttachment(p, kCVImageBufferContentLightLevelInfoKey, Data(s) as CFData, .shouldPropagate) }
    }

    /// The pictures are described in another way from the next one on. False if it can't go on with these.
    func take(_ new: Hevc.Sets) -> Bool {
        guard new.isComplete, let s = new.shape, s.bits == shape.bits, s.chroma == shape.chroma, let f = Self.format(new) else { return false }
        sets = new; shape = s; format = f
        return true
    }

    private static func formats(_ s: Hevc.Shape) -> [OSType]? {
        switch (s.chroma, s.bits) {
        case (1, 8): return [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        case (1, 10): return [kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange]
        default: return nil
        }
    }
    private static func format(_ sets: Hevc.Sets) -> CMVideoFormatDescription? {
        let all = sets.inOrder, joined = all.flatMap { $0 }
        var out: CMVideoFormatDescription?
        joined.withUnsafeBufferPointer { b in
            var at = b.baseAddress!, each: [UnsafePointer<UInt8>] = []
            for a in all { each.append(at); at += a.count }
            _ = CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: all.count, parameterSetPointers: each, parameterSetSizes: all.map(\.count),
                                                                    nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &out)
        }
        return out
    }

    private static func clock() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    /// The next picture. False if there's no memory for it.
    func give(_ p: UnsafePointer<UInt8>, _ look: Hevc.Look, at: Double, hurt damaged: Bool = false) -> Bool {
        var block: CMBlockBuffer?
        guard look.size > 0, CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: look.size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: look.size,
                                                                flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block else { return false }
        var to = 0
        for r in look.parts {
            var n = UInt32(r.count).bigEndian
            _ = CMBlockBufferReplaceDataBytes(with: &n, blockBuffer: block, offsetIntoDestination: to, dataLength: 4)
            _ = CMBlockBufferReplaceDataBytes(with: p + r.lowerBound, blockBuffer: block, offsetIntoDestination: to + 4, dataLength: r.count)
            to += 4 + r.count
        }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: at, preferredTimescale: 90000), decodeTimeStamp: .invalid), size = look.size
        var sample: CMSampleBuffer?
        _ = CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                      sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        guard let sample else { return false }
        cond.lock()
        if there.isEmpty, jobs.isEmpty { quiet = Self.clock() }
        if damaged { hurt.insert(next) }
        jobs.append(Job(number: next, at: at, spare: look.isSpare || look.isAside, key: look.isKey, light: light, sample: sample, format: format)); next += 1
        cond.broadcast(); cond.unlock()
        return true
    }

    /// The number that the next one gets, and how many were given and haven't come out.
    var number: Int { cond.lock(); defer { cond.unlock() }; return next }
    var underWay: Int { cond.lock(); defer { cond.unlock() }; return next - first - done.count }
    /// How long it takes for one picture, in seconds.
    var each: Double { cond.lock(); defer { cond.unlock() }; return pace }
    /// It has had something for so long that it won't answer any more. The first one takes longer: the decoder is only made then.
    var isStuck: Bool {
        cond.lock(); defer { cond.unlock() }
        // Nobody asked for a while: the app itself stood still, as when it's in the background. That's not the decoder's fault.
        let now = Self.clock(); if now - asked > 0.6 { quiet = now }; asked = now
        return !(there.isEmpty && jobs.isEmpty) && now - quiet > (answered ? 1 : 3) * Self.patience
    }
    #if targetEnvironment(simulator)
    nonisolated(unsafe) static var patience = 2.5
    #else
    nonisolated(unsafe) static var patience = 1.0
    #endif

    /// What has come out since. Waits up to `wait` seconds for something.
    func take(wait: Double = 0) -> [Made] {
        cond.lock(); defer { cond.unlock() }
        if wait > 0, done[first] == nil, next > first { cond.wait(until: Date().addingTimeInterval(wait)) }
        // It went on without a word about this one.
        if done.count >= 8, there.remove(first) != nil { done[first] = Made(number: first, at: 0, spare: true, key: false, hurt: hurt.remove(first) != nil, picture: nil, error: 0); quiet = Self.clock() }
        var out: [Made] = []
        while let m = done.removeValue(forKey: first) { out.append(m); first += 1 }
        return out
    }
    /// What it has at the moment, for finding out why it doesn't answer.
    var story: String { cond.lock(); defer { cond.unlock() }; return "it has \(there.sorted()), damaged \(hurt.sorted()), \(jobs.count) wait, its thread is \(inside ? "with Apple" : "free"), \(Self.hangs) were left behind" }
    /// It's left behind with all that it holds.
    func giveUp() { cond.lock(); givenUp = true; let damaged = !there.isDisjoint(with: hurt); cond.unlock(); Self.wasStuck(atDamaged: damaged); leave(wait: 0) }

    /// Nothing more is wanted from it at all. `wait`: so long at most until it has let go of everything, since the phone has only so many of them.
    func leave(wait: Double) {
        cond.lock()
        closing = true; jobs = []; done = [:]; cond.broadcast()
        let until = Date().addingTimeInterval(wait)
        while !ended, Date() < until { cond.wait(until: until) }
        // Ending it from here while its thread is still busy with it brings the app down; that thread does it when it comes back.
        cond.unlock()
    }

    private func came(_ j: Job, _ status: OSStatus, _ picture: CVPixelBuffer?) {
        if let picture { Self.dress(picture, j.light) }
        cond.lock()
        // It answers once for each, but better safe than sorry.
        if let one = there.min(), there.remove(j.number) != nil {
            let now = Self.clock(), damaged = hurt.remove(j.number) != nil
            if one == j.number { let took = min(0.5, now - quiet); if answered { pace += (took - pace) * (pace == 0 ? 1 : 0.02) }; quiet = now }
            answered = true
            if !closing, j.number >= first { done[j.number] = Made(number: j.number, at: j.at, spare: j.spare, key: j.key, hurt: damaged, picture: picture, error: picture == nil ? status : 0) }
            cond.broadcast()
        }
        cond.unlock()
    }

    /// The thread that hands them over.
    private func work() {
        var made: VTDecompressionSession?, error = noErr, current: CMVideoFormatDescription?
        cond.lock()
        while true {
            while jobs.isEmpty, !closing { cond.wait() }
            if closing { break }
            let j = jobs.removeFirst()
            if there.isEmpty, answered { quiet = Self.clock() }
            there.insert(j.number); inside = true
            cond.unlock()
            if current !== j.format {
                if let old = made, !VTDecompressionSessionCanAcceptFormatDescription(old, formatDescription: j.format) {
                    VTDecompressionSessionWaitForAsynchronousFrames(old); VTDecompressionSessionInvalidate(old); made = nil
                }
                if made == nil {
                    error = VTDecompressionSessionCreate(allocator: nil, formatDescription: j.format, decoderSpecification: nil, imageBufferAttributes: attributes, outputCallback: nil, decompressionSessionOut: &made)
                    // Then in whichever way it likes best.
                    if error != noErr { error = VTDecompressionSessionCreate(allocator: nil, formatDescription: j.format, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &made) }
                    if error == noErr, made == nil { error = kVTCouldNotCreateInstanceErr }
                    if let made { VTSessionSetProperty(made, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue) }
                }
                current = j.format
            }
            if let made {
                let s = VTDecompressionSessionDecodeFrame(made, sampleBuffer: j.sample, flags: ._EnableAsynchronousDecompression, infoFlagsOut: nil) { [weak self] status, _, picture, _, _ in
                    self?.came(j, status, picture)
                }
                if s != noErr { came(j, s, nil) }
            } else { came(j, error, nil) }
            cond.lock(); inside = false
        }
        cond.unlock()
        if let made { VTDecompressionSessionWaitForAsynchronousFrames(made); VTDecompressionSessionInvalidate(made) }
        cond.lock(); ended = true; there = []; cond.broadcast(); let back = givenUp; cond.unlock()
        if back { Self.cameBack() }
    }
}

/// How it has behaved.
extension PhoneDecoder {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var stuck = 0
    private nonisolated(unsafe) static var known: Bool?
    /// How often that was, with this system and this version of the app.
    private static let key = "decoderFrail", here = "\(ProcessInfo.processInfo.operatingSystemVersionString), \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")"
    private static var times: Int { let a = UserDefaults.standard.stringArray(forKey: key) ?? []; return a.first == here ? Int(a.last ?? "") ?? 0 : 0 }

    /// It didn't answer any more, and was left behind with all that it held.
    fileprivate static func wasStuck(atDamaged: Bool) {
        lock.lock(); defer { lock.unlock() }
        stuck += 1
        if atDamaged { known = true; UserDefaults.standard.set([here, "\(times + 1)"], forKey: key) }
    }
    /// It didn't come back from a damaged picture: since the app was started, or twice before.
    static var isFrail: Bool {
        lock.lock(); defer { lock.unlock() }
        if known == nil { known = times >= 2 }
        return known == true
    }
    /// It did in the end, and has let go of it.
    fileprivate static func cameBack() { lock.lock(); stuck = max(0, stuck - 1); lock.unlock() }
    /// Each that was left behind holds on to a lot of memory: there can't be many.
    static var isUsable: Bool { hangs < 6 }
    static var hangs: Int { lock.lock(); defer { lock.unlock() }; return stuck }
    static func fresh() { lock.lock(); stuck = 0; known = false; lock.unlock(); UserDefaults.standard.removeObject(forKey: key) }
}
#endif
