// How much there has to be before the clock of Apple's renderers begins to run: start SOUND PICTURES [now]
// SOUND: so many tenths of a second of sound are handed over before it's started, PICTURES: so many pictures, 25 a second. Four seconds later
// comes the rest. "now": it isn't to wait until there's enough (delaysRateChangeUntilHasSufficientMediaData).
import AVFoundation
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments.dropFirst().map { $0 }, tenths = args.count > 0 ? Int(args[0]) ?? 0 : 5, pictures = args.count > 1 ? Int(args[1]) ?? 0 : 5, atOnce = args.contains("now")
let sync = AVSampleBufferRenderSynchronizer(), audio = AVSampleBufferAudioRenderer(), layer = AVSampleBufferDisplayLayer()
sync.addRenderer(layer); sync.addRenderer(audio)
if atOnce { sync.delaysRateChangeUntilHasSufficientMediaData = false }
var asbd = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
var format: CMAudioFormatDescription?
CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
func sound(_ tenth: Int) -> CMSampleBuffer {
    let n = 4_800, len = n * 8
    var block: CMBlockBuffer?, out: CMSampleBuffer?, size = 8
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: len, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: len, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
    var a = [Float](repeating: 0, count: 2 * n)
    for i in 0..<n { let turn: Double = Double(i) * 440 / 48_000; let v = Float(sin(turn * 2 * Double.pi) * 0.05); a[2 * i] = v; a[2 * i + 1] = v }
    _ = a.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: len) }
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(value: CMTimeValue(tenth * n), timescale: 48_000), decodeTimeStamp: .invalid)
    CMSampleBufferCreate(allocator: nil, dataBuffer: block, dataReady: true, makeDataReadyCallback: nil, refcon: nil, formatDescription: format, sampleCount: n, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &out)
    return out!
}
func picture(_ i: Int) -> CMSampleBuffer {
    var pb: CVPixelBuffer?, out: CMSampleBuffer?, kind: CMVideoFormatDescription?
    CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &pb)
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb!, formatDescriptionOut: &kind)
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(value: CMTimeValue(i), timescale: 25), decodeTimeStamp: .invalid)
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb!, formatDescription: kind!, sampleTiming: &timing, sampleBufferOut: &out)
    return out!
}
for i in 0..<tenths { audio.enqueue(sound(i)) }
for i in 0..<pictures { layer.enqueue(picture(i)) }
print("== \(tenths) tenths of sound, \(pictures) pictures\(atOnce ? ", at once" : ""); enough: sound \(audio.hasSufficientMediaDataForReliablePlaybackStart), picture \(layer.hasSufficientMediaDataForReliablePlaybackStart)")
sync.setRate(1, time: .zero)
let t0 = CACurrentMediaTime(); var began = -1.0, more = false, next = 0.0
while CACurrentMediaTime() - t0 < 7 {
    let clock = CACurrentMediaTime() - t0, now = sync.currentTime().seconds
    if began < 0, now > 0.01 { began = clock; print(String(format: "%5.2f s: the clock runs", clock)) }
    if clock >= next { next += 1; print(String(format: "%5.2f s: the clock says %6.3f, pace %.1f, enough: sound %@, picture %@", clock, now, sync.rate, audio.hasSufficientMediaDataForReliablePlaybackStart ? "yes" : "no", layer.hasSufficientMediaDataForReliablePlaybackStart ? "yes" : "no")) }
    if !more, clock > 4 {
        more = true
        for i in tenths..<(tenths + 40) { audio.enqueue(sound(i)) }
        for i in pictures..<(pictures + 40) { layer.enqueue(picture(i)) }
        print(String(format: "%5.2f s: the rest comes", clock))
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
}
print(began < 0 ? "NEVER ran" : String(format: "ran after %.2f s", began))
