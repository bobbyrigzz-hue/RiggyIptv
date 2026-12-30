// Apple's decoder for HEVC (VideoToolbox) for running our engine on Linux: FFmpeg's in its clothes. It's strict, and it can be told to
// behave as badly as the real one does now and then.
import CFF
import Foundation

typealias OSStatus = Int32
typealias OSType = Int
typealias CFString = String
typealias CFDictionary = [String: Any]
let noErr: OSStatus = 0, kCFBooleanTrue = true
let kVTInvalidSessionErr: OSStatus = -12903, kVTVideoDecoderMalfunctionErr: OSStatus = -12911, kVTVideoDecoderNotAvailableNowErr: OSStatus = -12913
let kVTCouldNotCreateInstanceErr: OSStatus = -12907, kVTVideoDecoderUnsupportedDataFormatErr: OSStatus = -12910, kVTCouldNotFindVideoDecoderErr: OSStatus = -12906
let kCVPixelFormatType_420YpCbCr8BiPlanarFullRange = 2, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange = 3, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange = 4
let kCMBlockBufferAssureMemoryNowFlag: UInt32 = 1, kVTDecompressionPropertyKey_RealTime = "real"
typealias CFData = Data
enum CVAttachmentMode { case shouldPropagate }
let kCVImageBufferTransferFunctionKey = "curve", kCVImageBufferTransferFunction_ITU_R_2100_HLG = "HLG", kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ = "PQ"
let kCVImageBufferMasteringDisplayColorVolumeKey = "screen", kCVImageBufferContentLightLevelInfoKey = "level"
func CVBufferSetAttachment(_ b: CVPixelBuffer, _ k: String, _ v: Any, _ m: CVAttachmentMode) {}
struct VTDecodeFrameFlags: OptionSet { let rawValue: UInt32; static let _EnableAsynchronousDecompression = VTDecodeFrameFlags(rawValue: 1) }
struct VTDecodeInfoFlags {}

@discardableResult func CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: Any?, parameterSetCount n: Int, parameterSetPointers p: [UnsafePointer<UInt8>], parameterSetSizes s: [Int], nalUnitHeaderLength: Int32, extensions: Any?,
                                                         formatDescriptionOut: UnsafeMutablePointer<CMVideoFormatDescription?>) -> OSStatus {
    let f = CMFormat(); f.sets = (0..<n).map { Array(UnsafeBufferPointer(start: p[$0], count: s[$0])) }; formatDescriptionOut.pointee = f; return 0
}
@discardableResult func CMSampleBufferCreateReady(allocator: Any?, dataBuffer: CMBlockBuffer, formatDescription: CMFormat, sampleCount: Int, sampleTimingEntryCount: Int, sampleTimingArray: UnsafePointer<CMSampleTimingInfo>?, sampleSizeEntryCount: Int,
                               sampleSizeArray: UnsafePointer<Int>, sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>) -> OSStatus {
    let s = CMSampleBuffer(sampleTimingArray?.pointee.presentationTimeStamp.seconds ?? 0, 0); s.data = dataBuffer.data; s.format = formatDescription; sampleBufferOut.pointee = s; return 0
}

final class VTDecompressionSession: @unchecked Sendable {
    /// What's wrong with it. `silent`: after a damaged picture it doesn't answer any more, `blocks`: nor does it return; `back`: only after
    /// a few seconds. `gone`: it's been taken away, as when the app was in the background. `lenient`: it says nothing about damage.
    /// `dies`: after a damaged one it's gone. `strange`: it doesn't know HEVC. `mild`, as the real one is: it makes those that come after
    /// a damaged one out of what it has, and says nothing of a key picture that's damaged; `grey`: it paints those after a damaged one grey.
    struct Manner { var silent = false, blocks = false, back = true, gone = false, lenient = false, dies = false, mild = false, grey = false, strange = false, cost = 0.0 }
    nonisolated(unsafe) static var manner = Manner()
    private static let lock = NSLock()
    private nonisolated(unsafe) static var count = (made: 0, alive: 0, asked: 0, broke: 0)
    static var counts: (made: Int, alive: Int, asked: Int, broke: Int) { lock.lock(); defer { lock.unlock() }; return count }
    /// All that there are are gone, as when the app isn't on the screen.
    private nonisolated(unsafe) static var ago = 0.0
    static func endAll() { lock.lock(); ago = hostNow(); lock.unlock() }
    private let born = hostNow()
    private var isOld: Bool { Self.lock.lock(); defer { Self.lock.unlock() }; return born < Self.ago }
    static func change(_ f: (inout (made: Int, alive: Int, asked: Int, broke: Int)) -> Void) { lock.lock(); f(&count); lock.unlock() }

    fileprivate let queue = DispatchQueue(label: "apple"), cond = NSCondition()
    private var over = false, ctx: UnsafeMutablePointer<AVCodecContext>?, frame = av_frame_alloc(), broken = true, chain = false, made = false, hit = false
    fileprivate let shape: Hevc.Shape?

    init(_ f: CMFormat) {
        var s = Hevc.Sets(); for p in f.sets { s.take(p) }; shape = s.shape
        ctx = avcodec_alloc_context3(avcodec_find_decoder(AV_CODEC_ID_HEVC))
        var all: [UInt8] = []; for p in f.sets { all += [0, 0, 0, 1]; all += p }
        ctx!.pointee.extradata = av_mallocz(all.count + 64).assumingMemoryBound(to: UInt8.self); ctx!.pointee.extradata_size = Int32(all.count)
        all.withUnsafeBufferPointer { ctx!.pointee.extradata.update(from: $0.baseAddress!, count: all.count) }
        ctx!.pointee.thread_count = 1; ctx!.pointee.err_recognition = 1 | 2 | 4 | 8
        avcodec_open2(ctx, nil, nil)
        Self.change { $0.made += 1; $0.alive += 1 }
    }
    deinit { avcodec_free_context(&ctx); av_frame_free(&frame); Self.change { $0.alive -= 1 } }

    fileprivate var isOver: Bool { if isOld { return true }; cond.lock(); defer { cond.unlock() }; return over }
    fileprivate func end() { cond.lock(); over = true; cond.broadcast(); cond.unlock() }
    private func hang() { let until = Date().addingTimeInterval(Self.manner.back ? 3 : 1e9); cond.lock(); while Date() < until { cond.wait(until: until) }; cond.unlock() }

    fileprivate func make(_ s: CMSampleBuffer) -> (OSStatus, CVPixelBuffer?) {
        Self.change { $0.asked += 1 }
        if isOver || Self.manner.gone { return (kVTInvalidSessionErr, nil) }
        let kind = s.data[4] >> 1 & 63, key = (16...21).contains(kind), aside = (6...9).contains(kind), spare = kind < 16 && kind % 2 == 0
        if key { chain = !broken; broken = false }
        // It doesn't come back from one that has nothing to go by either.
        if broken, !made, Self.manner.silent { hang(); return (kVTInvalidSessionErr, nil) }
        if broken || (kind == 8 || kind == 9) && !chain { return (-17694, nil) }
        let cost = Self.manner.cost + RiggyEngine.toll; if cost > 0 { Thread.sleep(forTimeInterval: cost) }
        var d: [UInt8] = [], at = 0
        while at + 4 < s.data.count { let n = s.data[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }; d += [0, 0, 0, 1] + s.data[(at + 4)..<min(s.data.count, at + 4 + n)]; at += 4 + n }
        var p = av_packet_alloc(); av_new_packet(p, Int32(d.count)); d.withUnsafeBufferPointer { p!.pointee.data.update(from: $0.baseAddress!, count: d.count) }
        var bad = avcodec_send_packet(ctx, p) < 0; av_packet_free(&p)
        while true { let e = avcodec_receive_frame(ctx, frame); if e == -11 || e == AVERROR_END { break }; if e < 0 { bad = true; break }; if frame!.pointee.decode_error_flags != 0 { bad = true }; av_frame_unref(frame) }
        if bad, !Self.manner.lenient, !(Self.manner.mild && key) {
            Self.change { $0.broke += 1 }
            if !spare && !aside && !Self.manner.mild { broken = true; chain = false }
            if !spare && !aside { hit = true }
            if Self.manner.silent { hang(); return (kVTInvalidSessionErr, nil) }
            if Self.manner.dies { end(); return (kVTInvalidSessionErr, nil) }
            return (-12909, nil)
        }
        made = true
        let out = CVPixelBuffer(shape?.width ?? 16, shape?.height ?? 16)
        if key { hit = false }
        out.paint(Self.manner.grey && hit ? 128 : 40)
        return (0, out)
    }
}
private let AVERROR_END: Int32 = -541478725

@discardableResult func VTDecompressionSessionCreate(allocator: Any?, formatDescription: CMFormat, decoderSpecification: Any?, imageBufferAttributes: CFDictionary?, outputCallback: Any?, decompressionSessionOut: UnsafeMutablePointer<VTDecompressionSession?>) -> OSStatus {
    if VTDecompressionSession.manner.strange { return kVTVideoDecoderUnsupportedDataFormatErr }
    if VTDecompressionSession.manner.gone { return kVTVideoDecoderNotAvailableNowErr }
    decompressionSessionOut.pointee = VTDecompressionSession(formatDescription); return 0
}
@discardableResult func VTSessionSetProperty(_ s: VTDecompressionSession, key: String, value: Bool) -> OSStatus { 0 }
func VTDecompressionSessionCanAcceptFormatDescription(_ s: VTDecompressionSession, formatDescription f: CMFormat) -> Bool { var a = Hevc.Sets(); for p in f.sets { a.take(p) }; return a.shape == s.shape }
@discardableResult func VTDecompressionSessionWaitForAsynchronousFrames(_ s: VTDecompressionSession) -> OSStatus { s.queue.sync {}; return 0 }
func VTDecompressionSessionInvalidate(_ s: VTDecompressionSession) { s.end() }
func VTDecompressionSessionDecodeFrame(_ s: VTDecompressionSession, sampleBuffer: CMSampleBuffer, flags: VTDecodeFrameFlags, infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?,
                                       outputHandler: @escaping (OSStatus, VTDecodeInfoFlags, CVPixelBuffer?, CMTime, CMTime) -> Void) -> OSStatus {
    if s.isOver { return kVTInvalidSessionErr }
    let work = { let (e, p) = s.make(sampleBuffer); outputHandler(e, VTDecodeInfoFlags(), p, CMTime(seconds: sampleBuffer.at, preferredTimescale: 1), .invalid) }
    if VTDecompressionSession.manner.blocks { s.queue.sync(execute: work) } else { s.queue.async(execute: work) }
    return 0
}
