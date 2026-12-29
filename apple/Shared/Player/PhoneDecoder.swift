#if canImport(VideoToolbox)
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// The phone's own decoder for pictures in HEVC, spoken to directly.
///
/// FFmpeg knows a way to it as well, and that's what all others go by. But it hands over one picture and waits until that's done, for
/// each of them. Given a damaged one the decoder may never answer, and then the picture stands still for good; and with fifty pictures
/// of 4K in a second there's hardly time to wait for every single one. So here a thread of its own hands them over, a few at a time,
/// and nobody waits for that: whoever wants pictures looks at how long there has been no answer (`silent`), and leaves it behind.
final class PhoneDecoder: @unchecked Sendable {
    /// What became of a picture: itself, or why there's none.
    struct Made { let number: Int, at: Double; let picture: CVPixelBuffer?; let error: Int32 }
    /// Something's wrong with the decoder itself, not with what it was given.
    static func isGone(_ e: Int32) -> Bool { [kVTInvalidSessionErr, kVTVideoDecoderMalfunctionErr, kVTVideoDecoderNotAvailableNowErr, kVTCouldNotCreateInstanceErr, kVTVideoDecoderUnsupportedDataFormatErr].contains(e) }

    private struct Job { let number: Int, at: Double; let sample: CMSampleBuffer }
    private let cond = NSCondition()
    private var jobs: [Job] = [], done: [Int: Made] = [:]
    /// The next one that's given, and the next one to come out: they come out in the order in which they were given.
    private var next = 0, first = 0
    /// Those that Apple has, and since when the first of them could have come back.
    private var there: Set<Int> = [], quiet = 0.0
    private var closing = false, ended = false
    private var session: VTDecompressionSession?
    private let format: CMVideoFormatDescription, attributes: CFDictionary

    let sets: Hevc.Sets, shape: Hevc.Shape

    /// Nil for a kind that it doesn't know.
    init?(_ sets: Hevc.Sets) {
        guard sets.isComplete, let shape = sets.shape, let format = Self.format(sets), let formats = Self.formats(shape) else { return nil }
        self.sets = sets; self.shape = shape; self.format = format
        attributes = [kCVPixelBufferPixelFormatTypeKey: formats, kCVPixelBufferIOSurfacePropertiesKey: [:] as [CFString: Any]] as [CFString: Any] as CFDictionary
        let t = Thread { [self] in work() }
        t.name = "RiggyEngine.decoder"; t.qualityOfService = .userInitiated
        t.start()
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
        var out: CMFormatDescription?
        joined.withUnsafeBufferPointer { b in
            var at = b.baseAddress!, where_: [UnsafePointer<UInt8>] = []
            for a in all { where_.append(at); at += a.count }
            CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: all.count, parameterSetPointers: where_, parameterSetSizes: all.map(\.count),
                                                                nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &out)
        }
        return out
    }

    private static func clock() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    /// The next picture. False if there's no memory for it.
    func give(_ p: UnsafePointer<UInt8>, _ parts: [Range<Int>], size: Int, at: Double) -> Bool {
        var block: CMBlockBuffer?
        guard size > 0, CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: size,
                                                           flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block else { return false }
        var to = 0
        for r in parts {
            var n = UInt32(r.count).bigEndian
            CMBlockBufferReplaceDataBytes(with: &n, blockBuffer: block, offsetIntoDestination: to, dataLength: 4)
            CMBlockBufferReplaceDataBytes(with: p + r.lowerBound, blockBuffer: block, offsetIntoDestination: to + 4, dataLength: r.count)
            to += 4 + r.count
        }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: at, preferredTimescale: 90000), decodeTimeStamp: .invalid), size = size
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                  sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        guard let sample else { return false }
        cond.lock()
        jobs.append(Job(number: next, at: at, sample: sample)); next += 1
        cond.broadcast(); cond.unlock()
        return true
    }

    /// How many were given and haven't come out.
    var underWay: Int { cond.lock(); defer { cond.unlock() }; return next - first - done.count }
    /// For how many seconds there has been no answer to what it was given.
    var silent: Double { cond.lock(); defer { cond.unlock() }; return there.isEmpty ? 0 : Self.clock() - quiet }

    /// What has come out since. Waits up to `wait` seconds for something.
    func take(wait: Double = 0) -> [Made] {
        cond.lock(); defer { cond.unlock() }
        if wait > 0, done[first] == nil, next > first { cond.wait(until: Date().addingTimeInterval(wait)) }
        var out: [Made] = []
        while let m = done.removeValue(forKey: first) { out.append(m); first += 1 }
        return out
    }

    /// Nothing more is wanted from it. `wait`: so long at most until it has let go of everything, since the phone has only so many of them.
    func leave(wait: Double) {
        cond.lock()
        closing = true; jobs = []; cond.broadcast()
        let until = Date().addingTimeInterval(wait)
        while !ended, Date() < until { cond.wait(until: until) }
        let stuck = ended ? nil : session
        cond.unlock()
        // It doesn't answer. This may bring it back, or not come back either.
        if let stuck, wait > 0 { Thread.detachNewThread { VTDecompressionSessionInvalidate(stuck) } }
    }

    private func came(_ n: Int, _ at: Double, _ status: OSStatus, _ picture: CVPixelBuffer?) {
        cond.lock()
        // It answers once for each, but better safe than sorry.
        if let one = there.min(), there.remove(n) != nil {
            if one == n { quiet = Self.clock() }
            if !closing { done[n] = Made(number: n, at: at, picture: picture, error: picture == nil ? status : 0) }
            cond.broadcast()
        }
        cond.unlock()
    }

    /// The thread that hands them over.
    private func work() {
        var made: VTDecompressionSession?
        let e = VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: attributes, outputCallback: nil, decompressionSessionOut: &made)
        if let made { VTSessionSetProperty(made, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue) }
        cond.lock(); session = made
        while true {
            while jobs.isEmpty, !closing { cond.wait() }
            if closing { break }
            let j = jobs.removeFirst()
            if there.isEmpty { quiet = Self.clock() }
            there.insert(j.number)
            cond.unlock()
            if let made {
                let s = VTDecompressionSessionDecodeFrame(made, sampleBuffer: j.sample, flags: ._EnableAsynchronousDecompression, infoFlagsOut: nil) { [weak self] status, _, picture, _, _ in
                    self?.came(j.number, j.at, status, picture)
                }
                if s != noErr { came(j.number, j.at, s, nil) }
            } else { came(j.number, j.at, e == noErr ? kVTCouldNotCreateInstanceErr : e, nil) }
            cond.lock()
        }
        cond.unlock()
        if let made { VTDecompressionSessionWaitForAsynchronousFrames(made); VTDecompressionSessionInvalidate(made) }
        cond.lock(); session = nil; ended = true; cond.broadcast(); cond.unlock()
    }
}
#endif
