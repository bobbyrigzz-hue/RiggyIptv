// The few parts of UIKit, AVFoundation, Core Media and Core Video that our engine speaks to, for running it on Linux.
// The screen and the loudspeaker write down what they were given and when, so that a test can tell what would have been
// seen and heard. Their clock runs as the phone's does.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

func hostNow() -> Double { var t = timespec(); clock_gettime(CLOCK_MONOTONIC, &t); return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }

// MARK: UIKit

class CALayer { required init() {} }
final class UIColor { static let black = UIColor() }
class UIView {
    class var layerClass: AnyClass { CALayer.self }
    private(set) lazy var layer: CALayer = (type(of: self).layerClass as! CALayer.Type).init()
    var backgroundColor: UIColor?
    init(frame: CGRect) {}
    required init?(coder: NSCoder) { fatalError() }
    convenience init() { self.init(frame: .zero) }
}

// MARK: times

typealias CMTimeValue = Int64
struct CMTime {
    var seconds: Double, isValid = true
    var isIndefinite: Bool { false }
    init(seconds: Double, preferredTimescale: Int32) { self.seconds = seconds }
    init(value: CMTimeValue, timescale: Int32) { seconds = Double(value) / Double(timescale) }
    private init(_ s: Double, _ v: Bool) { seconds = s; isValid = v }
    static let zero = CMTime(0, true), invalid = CMTime(.nan, false), negativeInfinity = CMTime(-.infinity, true), positiveInfinity = CMTime(.infinity, true)
}
struct CMTimeRange { var start: CMTime, duration: CMTime }
struct CMSampleTimingInfo { var duration: CMTime, presentationTimeStamp: CMTime, decodeTimeStamp: CMTime }

// MARK: samples

final class CVPixelBuffer {
    let width: Int, height: Int, stride: Int, planes: [UnsafeMutableRawPointer]
    init(_ w: Int, _ h: Int) {
        width = w; height = h; stride = (w + 63) / 64 * 64
        planes = [.allocate(byteCount: stride * (h + 2), alignment: 64), .allocate(byteCount: stride * (h / 2 + 2), alignment: 64)]
    }
    deinit { planes.forEach { $0.deallocate() } }
    /// All of it is of the same grey.
    func paint(_ v: UInt8) { planes[0].initializeMemory(as: UInt8.self, repeating: v, count: stride * height); planes[1].initializeMemory(as: UInt8.self, repeating: v, count: stride * (height / 2)) }
    var isGrey: Bool { planes[0].load(fromByteOffset: stride * (height / 2) + width / 2, as: UInt8.self) == 128 && planes[1].load(fromByteOffset: stride * (height / 4) + width / 2, as: UInt8.self) == 128 }
    nonisolated(unsafe) static var greyShown = 0
}
final class CVPixelBufferPool { let w: Int, h: Int; init(_ w: Int, _ h: Int) { self.w = w; self.h = h } }
let kCVPixelBufferPixelFormatTypeKey = "f", kCVPixelBufferWidthKey = "w", kCVPixelBufferHeightKey = "h", kCVPixelBufferIOSurfacePropertiesKey = "s", kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange = 1
func CVPixelBufferPoolCreate(_ a: Any?, _ b: Any?, _ attrs: [String: Any], _ out: UnsafeMutablePointer<CVPixelBufferPool?>) { out.pointee = CVPixelBufferPool(attrs["w"] as! Int, attrs["h"] as! Int) }
func CVPixelBufferPoolCreatePixelBuffer(_ a: Any?, _ p: CVPixelBufferPool, _ out: UnsafeMutablePointer<CVPixelBuffer?>) { out.pointee = CVPixelBuffer(p.w, p.h) }
struct CVPixelBufferLockFlags: OptionSet { let rawValue: Int; static let readOnly = CVPixelBufferLockFlags(rawValue: 1) }
func CVPixelBufferLockBaseAddress(_ b: CVPixelBuffer, _ f: CVPixelBufferLockFlags) {}
func CVPixelBufferUnlockBaseAddress(_ b: CVPixelBuffer, _ f: CVPixelBufferLockFlags) {}
func CVPixelBufferGetPixelFormatType(_ b: CVPixelBuffer) -> Int { kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange }
func CVPixelBufferGetBaseAddressOfPlane(_ b: CVPixelBuffer, _ i: Int) -> UnsafeMutableRawPointer? { b.planes[i] }
func CVPixelBufferGetBytesPerRowOfPlane(_ b: CVPixelBuffer, _ i: Int) -> Int { b.stride }
func CVPixelBufferGetWidth(_ b: CVPixelBuffer) -> Int { b.width }
func CVPixelBufferGetHeight(_ b: CVPixelBuffer) -> Int { b.height }
func CVPixelBufferGetDataSize(_ b: CVPixelBuffer) -> Int { b.width * b.height * 3 / 2 }
func os_proc_available_memory() -> Int { 1 << 30 }
final class AVAudioSession { static let one = AVAudioSession(); static func sharedInstance() -> AVAudioSession { one }; nonisolated(unsafe) static var delay = 0.01; var outputLatency: Double { Self.delay } }
enum Spots { static func read(_ b: CVPixelBuffer) -> [UInt8]? { nil } }

final class CMFormat { var sets: [[UInt8]] = [] }
typealias CMFormatDescription = CMFormat
typealias CMVideoFormatDescription = CMFormat
typealias CMAudioFormatDescription = CMFormat
func CMVideoFormatDescriptionCreateForImageBuffer(allocator: Any?, imageBuffer: CVPixelBuffer, formatDescriptionOut: UnsafeMutablePointer<CMVideoFormatDescription?>) { formatDescriptionOut.pointee = CMFormat() }
struct AudioStreamBasicDescription { var mSampleRate: Float64, mFormatID: Int, mFormatFlags: Int, mBytesPerPacket: UInt32, mFramesPerPacket: UInt32, mBytesPerFrame: UInt32, mChannelsPerFrame: UInt32, mBitsPerChannel: UInt32, mReserved: UInt32 }
let kAudioFormatLinearPCM = 1, kAudioFormatFlagIsFloat = 1, kAudioFormatFlagIsPacked = 8
func CMAudioFormatDescriptionCreate(allocator: Any?, asbd: UnsafePointer<AudioStreamBasicDescription>, layoutSize: Int, layout: Any?, magicCookieSize: Int, magicCookie: Any?, extensions: Any?, formatDescriptionOut: UnsafeMutablePointer<CMAudioFormatDescription?>) { formatDescriptionOut.pointee = CMFormat() }
final class CMBlockBuffer { var data: [UInt8]; init(_ n: Int) { data = .init(repeating: 0, count: n) } }
@discardableResult func CMBlockBufferCreateWithMemoryBlock(allocator: Any?, memoryBlock: Any?, blockLength: Int, blockAllocator: Any?, customBlockSource: Any?, offsetToData: Int, dataLength: Int, flags: UInt32, blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>) -> Int32 { blockBufferOut.pointee = CMBlockBuffer(blockLength); return 0 }
@discardableResult func CMBlockBufferReplaceDataBytes(with p: UnsafeRawPointer, blockBuffer: CMBlockBuffer, offsetIntoDestination: Int, dataLength: Int) -> Int32 { blockBuffer.data.withUnsafeMutableBytes { $0.baseAddress!.advanced(by: offsetIntoDestination).copyMemory(from: p, byteCount: dataLength) }; return 0 }
final class CMSampleBuffer: @unchecked Sendable { let at: Double, lasts: Double; var data: [UInt8] = [], format: CMFormat?; init(_ at: Double, _ lasts: Double) { self.at = at; self.lasts = lasts } }
func CMSampleBufferCreateReadyWithImageBuffer(allocator: Any?, imageBuffer: CVPixelBuffer, formatDescription: CMVideoFormatDescription, sampleTiming: UnsafePointer<CMSampleTimingInfo>, sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>) { if imageBuffer.isGrey { CVPixelBuffer.greyShown += 1 }; sampleBufferOut.pointee = CMSampleBuffer(sampleTiming.pointee.presentationTimeStamp.seconds, 0) }
func CMSampleBufferCreate(allocator: Any?, dataBuffer: CMBlockBuffer, dataReady: Bool, makeDataReadyCallback: Any?, refcon: Any?, formatDescription: CMAudioFormatDescription, sampleCount: Int, sampleTimingEntryCount: Int, sampleTimingArray: UnsafePointer<CMSampleTimingInfo>, sampleSizeEntryCount: Int, sampleSizeArray: UnsafePointer<Int>, sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>) {
    sampleBufferOut.pointee = CMSampleBuffer(sampleTimingArray.pointee.presentationTimeStamp.seconds, sampleTimingArray.pointee.duration.seconds * Double(sampleCount))
}

// MARK: the screen, the loudspeaker and their clock

struct AVLayerVideoGravity { static let resizeAspect = AVLayerVideoGravity(), resizeAspectFill = AVLayerVideoGravity() }
struct AVAudioTimePitchAlgorithm { static let timeDomain = AVAudioTimePitchAlgorithm() }
enum AVQueuedSampleBufferRenderingStatus { case unknown, rendering, failed }

/// What was given to a renderer: which moment it's for, how long it lasts, and when it came.
struct Given { let at: Double, lasts: Double, came: Double }

protocol AVQueuedSampleBufferRendering: AnyObject { var clock: AVSampleBufferRenderSynchronizer? { get set } }

final class AVSampleBufferRenderSynchronizer {
    nonisolated(unsafe) static weak var last: AVSampleBufferRenderSynchronizer?
    init() { Self.last = self }
    var delaysRateChangeUntilHasSufficientMediaData = true
    private let lock = NSLock()
    private var host = hostNow(), media = 0.0, pace: Float = 0
    /// The sound's renderer counts on from where it was: after a leap the clock stands still until then, unless that one was emptied.
    private var until = 0.0, counts = false
    private weak var sound: AVSampleBufferAudioRenderer?
    /// Every change of the clock: when, what it showed from then on, and how fast it went.
    private(set) var turns: [(host: Double, media: Double, rate: Float)] = []
    func addRenderer(_ r: AVQueuedSampleBufferRendering) { r.clock = self; if let s = r as? AVSampleBufferAudioRenderer { sound = s } }
    fileprivate func emptied() { lock.lock(); counts = false; lock.unlock() }
    private func now(_ h: Double) -> Double { media + max(0, h - max(host, until)) * Double(pace) }
    func currentTime() -> CMTime { lock.lock(); defer { lock.unlock() }; return CMTime(seconds: now(hostNow()), preferredTimescale: 1) }
    private func turned(_ h: Double) {
        turns.removeAll { $0.host > h }
        if until > h { turns.append((h, media, 0)); turns.append((until, media, pace)) } else { turns.append((h, media, pace)) }
        if pace > 0, sound != nil { counts = true }
    }
    func setRate(_ r: Float, time: CMTime) {
        lock.lock(); let h = hostNow(), far = time.seconds - now(h)
        until = r > 0 && counts && far > 0.02 ? h + far / Double(r) : 0
        host = h; media = time.seconds; pace = r; turned(h); lock.unlock()
    }
    var rate: Float {
        get { lock.lock(); defer { lock.unlock() }; return pace }
        set { lock.lock(); let h = hostNow(); media = now(h); host = h; pace = newValue; until = 0; turned(h); lock.unlock() }
    }
    func fresh() { lock.lock(); turns = [(hostNow(), now(hostNow()), pace)]; lock.unlock() }
}

extension Notification.Name { static let AVSampleBufferAudioRendererWasFlushedAutomatically = Notification.Name("flushed") }
let AVSampleBufferAudioRendererFlushTimeKey = "time"
extension NSValue {
    convenience init(time t: CMTime) { var s = t.seconds; self.init(bytes: &s, objCType: "d") }
    var timeValue: CMTime { var s = 0.0; getValue(&s); return CMTime(seconds: s, preferredTimescale: 1) }
}

final class AVVideoPerformanceMetrics { let totalNumberOfFrames = 0, numberOfDroppedFrames = 0 }
final class AVSampleBufferVideoRenderer { func loadVideoPerformanceMetrics(_ f: @escaping (AVVideoPerformanceMetrics?) -> Void) { f(nil) } }
final class AVSampleBufferDisplayLayer: CALayer, AVQueuedSampleBufferRendering {
    weak var clock: AVSampleBufferRenderSynchronizer?
    var videoGravity = AVLayerVideoGravity.resizeAspect
    var status = AVQueuedSampleBufferRenderingStatus.rendering
    /// How many pictures it takes ahead.
    nonisolated(unsafe) static var room = 30
    private let lock = NSLock()
    private var waiting: [Double] = []
    private var all: [Given] = []
    var given: [Given] { lock.lock(); defer { lock.unlock() }; return all }
    var isReadyForMoreMediaData: Bool { let now = clock?.currentTime().seconds ?? 0; lock.lock(); defer { lock.unlock() }; waiting.removeAll { $0 <= now }; return waiting.count < Self.room }
    func enqueue(_ s: CMSampleBuffer) { lock.lock(); waiting.append(s.at); all.append(Given(at: s.at, lasts: 0, came: hostNow())); lock.unlock() }
    func flush() { lock.lock(); let t = hostNow(), now = clock?.currentTime().seconds ?? 0; all.removeAll { $0.at > now && $0.came < t }; waiting = []; lock.unlock() }
    func flushAndRemoveImage() { flush() }
    let sampleBufferRenderer = AVSampleBufferVideoRenderer()
    func fresh() { lock.lock(); all = []; lock.unlock() }
}

final class AVSampleBufferAudioRenderer: NSObject, AVQueuedSampleBufferRendering {
    nonisolated(unsafe) static weak var last: AVSampleBufferAudioRenderer?
    override init() { super.init(); Self.last = self }
    weak var clock: AVSampleBufferRenderSynchronizer?
    var audioTimePitchAlgorithm = AVAudioTimePitchAlgorithm.timeDomain
    var status = AVQueuedSampleBufferRenderingStatus.rendering
    /// How many seconds it takes ahead.
    nonisolated(unsafe) static var room = 1.5
    private let lock = NSLock()
    private var waiting: [Given] = [], all: [Given] = []
    var given: [Given] { lock.lock(); defer { lock.unlock() }; return all }
    var isReadyForMoreMediaData: Bool {
        let now = clock?.currentTime().seconds ?? 0; lock.lock(); defer { lock.unlock() }
        waiting.removeAll { $0.at + $0.lasts <= now }
        return waiting.reduce(0) { $0 + $1.lasts } < Self.room
    }
    func enqueue(_ s: CMSampleBuffer) { let g = Given(at: s.at, lasts: s.lasts, came: hostNow()); lock.lock(); waiting.append(g); all.append(g); lock.unlock() }
    func flush() { clock?.emptied(); lock.lock(); let now = clock?.currentTime().seconds ?? 0; all.removeAll { $0.at > now }; waiting = []; lock.unlock() }
    func fresh() { lock.lock(); all = []; lock.unlock() }
}

// MARK: picture in picture

struct CMVideoDimensions {}
protocol AVPictureInPictureSampleBufferPlaybackDelegate: AnyObject {}
final class AVPictureInPictureController { func invalidatePlaybackState() {} }

/// The screen that's being looked at.
enum RiggyVideoViewShown { nonisolated(unsafe) static weak var last: AVSampleBufferDisplayLayer? }
