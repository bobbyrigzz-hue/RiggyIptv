// Does a larger lead help, and does it do any harm? Pictures come from a thread that takes a while for each and longer for one now
// and then, as a decoder does; the screen gets them as soon as it says that it's ready, or half a second ahead whatever it says.
// Apple's own count says how many were dropped. What layer.txt asked: it's ready for 5 to 7 pictures, and for 1.0 to 1.45 s of sound.
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

setvbuf(stdout, nil, _IOLBF, 0)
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
final class Told: @unchecked Sendable { var text = "" }
func run(_ name: String, _ w: Int, _ h: Int, _ f: OSType, _ fps: Double, lead: Bool, cost: Double, jolt: Double, secs: Double, host: CALayer?) {
    let sync = AVSampleBufferRenderSynchronizer(), layer = AVSampleBufferDisplayLayer()
    layer.frame = CGRect(x: 0, y: 0, width: 640, height: 360); host?.addSublayer(layer); CATransaction.flush()
    sync.addRenderer(layer); sync.setRate(0, time: .zero)
    let pictures = (0..<18).map { _ in picture(w, h, f) }
    var n = 0, late = 0, started = false, begun = 0.0
    let total = Int(secs * fps)
    let t = Thread {
        while n < total {
            // Making it
            let c = n % Int(fps) == Int(fps) / 2 ? jolt : cost; Thread.sleep(forTimeInterval: c)
            let at = Double(n) / fps
            while lead ? at - (started ? sync.currentTime().seconds : 0) > min(0.5, 12 / fps) : !layer.isReadyForMoreMediaData {
                if !started { started = true; begun = CACurrentMediaTime(); sync.setRate(1, time: .zero) }
                Thread.sleep(forTimeInterval: 0.004)
            }
            if started, sync.currentTime().seconds > at + 0.002 { late += 1 }
            layer.enqueue(sample(pictures[n % 18], at)); n += 1
        }
    }
    t.qualityOfService = .userInitiated; t.start()
    let end = Date().addingTimeInterval(secs + 3); while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    let told = Told(), done = DispatchSemaphore(value: 0)
    if #available(macOS 14.4, iOS 17.4, *) {
        layer.sampleBufferRenderer.loadVideoPerformanceMetrics { m in
            told.text = m.map { "Apple counts \($0.totalNumberOfFrames) pictures, \($0.numberOfDroppedFrames) dropped, \($0.numberOfCorruptedFrames) broken, \(String(format: "%.2f", $0.totalAccumulatedFrameDelay)) s late in all" } ?? "Apple counts nothing"; done.signal()
        }
        let until = Date().addingTimeInterval(5); while done.wait(timeout: .now()) != .success, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
    // And does it still take pictures afterwards?
    layer.enqueue(sample(pictures[0], sync.currentTime().seconds + 0.1)); RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    print(String(format: "%@, %@: %d pictures, %d handed over too late; %@; status %d after it, clock %.1f after %.1f s", name, lead ? "half a second ahead" : "when it's ready", n, late, told.text, layer.status.rawValue, sync.currentTime().seconds, CACurrentMediaTime() - begun))
    sync.rate = 0; layer.flushAndRemoveImage(); layer.removeFromSuperlayer()
}
var host: CALayer?
#if os(macOS)
let app = NSApplication.shared; app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 50, y: 50, width: 640, height: 360), styleMask: [.titled], backing: .buffered, defer: false)
window.contentView!.wantsLayer = true; window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); host = window.contentView!.layer
RunLoop.main.run(until: Date().addingTimeInterval(1))
#endif
let v8 = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, v10 = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
for (name, w, h, f, fps) in [("HD, 50 a second", 1920, 1080, v8, 50.0), ("4K, 50 a second", 3840, 2160, v10, 50.0), ("4K, 25 a second", 3840, 2160, v10, 25.0)] {
    for lead in [false, true] {
        run(name + ", 8 ms each", w, h, f, fps, lead: lead, cost: 0.008, jolt: 0.008, secs: 6, host: host)
        run(name + ", 8 ms each and 120 ms for one a second", w, h, f, fps, lead: lead, cost: 0.008, jolt: 0.120, secs: 6, host: host)
    }
}
print("done"); exit(0)
