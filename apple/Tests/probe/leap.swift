// Whether the clock of Apple's renderers can leap over a part that's missing, while it runs: leap [how]
// how: "same" sets the time and leaves the pace, "stop" stops it first, "late" hands the sound after the gap over only then. With all
// three the clock says the new time at once, and then it stands still for as long as the gap is: the sound's renderer still counts it.
// "flush" empties that one and gives it the same sound once more, "flushstop" stops the clock for it, "copies" gives it copies,
// "from" only takes back what comes after the gap, "back" leaps back by half a second, as "goon" stops for a second and goes on there.
import AVFoundation
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let how = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "same"
let sync = AVSampleBufferRenderSynchronizer(), audio = AVSampleBufferAudioRenderer()
sync.addRenderer(audio)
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
// Three seconds of it, four are missing, and then it goes on.
let before = Array(0..<30).map(sound), after = Array(70..<140).map(sound)
for s in before { audio.enqueue(s) }
if how != "late" { for s in after { audio.enqueue(s) } }
sync.setRate(1, time: .zero)
let t0 = CACurrentMediaTime(); var leapt = false, next = 0.0
print("== \(how)")
while CACurrentMediaTime() - t0 < 9 {
    let clock = CACurrentMediaTime() - t0, now = sync.currentTime().seconds
    if clock >= next { next += 0.5; print(String(format: "%5.2f s: the clock says %6.3f, pace %.1f, ready %@, state %d %@", clock, now, sync.rate, audio.isReadyForMoreMediaData ? "yes" : "no", audio.status.rawValue, audio.error.map { "\($0)" } ?? "")) }
    if !leapt, now > 2.96 {
        leapt = true
        if how == "stop" || how == "flushstop" { sync.rate = 0 }
        if how.hasPrefix("flush") || how == "copies" { audio.flush() }
        if how == "from" { audio.flush(fromSourceTime: CMTime(value: 3 * 48_000, timescale: 48_000)) { print("taken back: \($0)") } }
        sync.setRate(1, time: CMTime(value: 7 * 90_000, timescale: 90_000))
        print(String(format: "%5.2f s: leap; the clock says %.3f", CACurrentMediaTime() - t0, sync.currentTime().seconds))
        if ["late", "flush", "flushstop", "from"].contains(how) { for s in after { audio.enqueue(s) } }
        if how == "copies" { for i in 70..<140 { audio.enqueue(sound(i)) } }
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
}
