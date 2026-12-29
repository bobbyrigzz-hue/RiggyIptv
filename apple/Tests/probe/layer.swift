// How much Apple's screen layer and loudspeaker take ahead: how many pictures of a size, and how many seconds of sound, before
// they say that they have enough. Run on a Mac and in a simulator (probe-mac.yml); our engine's rules are made for what comes out.
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
func say(_ s: String) { print(s) }
func footprint() -> Double {
    var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
    return r == KERN_SUCCESS ? Double(i.phys_footprint) / 1e6 : -1
}
func picture(_ w: Int, _ h: Int, _ f: OSType) -> CVPixelBuffer {
    var p: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, f, [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &p)
    return p!
}
func sample(_ p: CVPixelBuffer, _ t: Double) -> CMSampleBuffer {
    var d: CMVideoFormatDescription?, s: CMSampleBuffer?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: p, formatDescriptionOut: &d)
    var i = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 90000), decodeTimeStamp: .invalid)
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: p, formatDescription: d!, sampleTiming: &i, sampleBufferOut: &s)
    return s!
}
var asbd = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
var soundFormat: CMAudioFormatDescription?
CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &soundFormat)
func sound(_ from: Int, _ n: Int) -> CMSampleBuffer {
    var b: CMBlockBuffer?, s: CMSampleBuffer?
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 8, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n * 8, flags: 0, blockBufferOut: &b)
    CMBlockBufferFillDataBytes(with: 0, blockBuffer: b!, offsetIntoDestination: 0, dataLength: n * 8)
    var t = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000), presentationTimeStamp: CMTime(value: CMTimeValue(from), timescale: 48000), decodeTimeStamp: .invalid), size = 8
    CMSampleBufferCreate(allocator: nil, dataBuffer: b, dataReady: true, makeDataReadyCallback: nil, refcon: nil, formatDescription: soundFormat, sampleCount: n, sampleTimingEntryCount: 1, sampleTimingArray: &t, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &s)
    return s!
}
func run(_ name: String, _ w: Int, _ h: Int, _ f: OSType, _ fps: Double, own: Bool) {
    let sync = AVSampleBufferRenderSynchronizer(), layer = AVSampleBufferDisplayLayer(), audio = AVSampleBufferAudioRenderer()
    layer.frame = CGRect(x: 0, y: 0, width: 400, height: 225)
    sync.addRenderer(layer); sync.addRenderer(audio)
    sync.setRate(0, time: .zero)
    let one = picture(w, h, f), before = footprint()
    var n = 0, m = 0, worst = 0.0
    func feed(_ most: Int) {
        while layer.isReadyForMoreMediaData, n < most {
            let t0 = CACurrentMediaTime(); layer.enqueue(sample(own ? picture(w, h, f) : one, Double(n) / fps)); worst = max(worst, CACurrentMediaTime() - t0); n += 1
        }
        while audio.isReadyForMoreMediaData, m < 400 { audio.enqueue(sound(m * 2400, 2400)); m += 1 }
    }
    for _ in 0..<40 { feed(own ? 60 : 400); usleep(20_000) }
    say(String(format: "%@: standing: %d pictures (%.2f s), %.2f s of sound; status %d; %.0f MB more", name, n, Double(n) / fps, Double(m) / 20, layer.status.rawValue, footprint() - before))
    sync.setRate(1, time: .zero)
    var least = 99.0, most = 0.0, sl = 99.0, sm = 0.0; let end = CACurrentMediaTime() + 4
    while CACurrentMediaTime() < end {
        feed(10_000); let now = sync.currentTime().seconds
        if now > 1.5 { let v = Double(n) / fps - now, s = Double(m) / 20 - now; least = min(least, v); most = max(most, v); sl = min(sl, s); sm = max(sm, s) }
        usleep(4_000)
    }
    say(String(format: "%@: running: %.2f to %.2f s of pictures ahead, %.2f to %.2f s of sound; clock at %.2f after 4 s; handing one over took at most %.1f ms; status %d", name, least, most, sl, sm, sync.currentTime().seconds, worst * 1000, layer.status.rawValue))
    sync.setRate(0, time: sync.currentTime())
    let k = n; for _ in 0..<20 { feed(10_000); usleep(20_000) }
    say(String(format: "%@: stopped: %d more", name, n - k))
    layer.flushAndRemoveImage(); audio.flush(); sync.setRate(0, time: .zero)
}
let v8 = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, v10 = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
run("SD 25", 720, 576, v8, 25, own: false)
run("HD 25", 1280, 720, v8, 25, own: false)
run("HD 50", 1920, 1080, v8, 50, own: false)
run("4K 25", 3840, 2160, v10, 25, own: false)
run("4K 50", 3840, 2160, v10, 50, own: false)
run("4K 50, every picture its own", 3840, 2160, v10, 50, own: true)
say("done")
exit(0)
