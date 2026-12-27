import CoreVideo
import SwiftUI
import UIKit

// The picture that's playing throws a soft light on the page around it, as a television does in a dark room.

/// The picture made very small, 16 by 9 spots of colour, and the light that's made from them.
enum Spots {
    static let w = 16, h = 9

    /// Reads the spots from a decoded picture (red, green, blue for each). Only a few hundred points are looked at.
    static func read(_ pb: CVPixelBuffer) -> [UInt8]? {
        let deep: Bool, full: Bool
        switch CVPixelBufferGetPixelFormatType(pb) {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange: (deep, full) = (false, false)
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_422YpCbCr8BiPlanarFullRange: (deep, full) = (false, true)
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange: (deep, full) = (true, false)
        case kCVPixelFormatType_420YpCbCr10BiPlanarFullRange, kCVPixelFormatType_422YpCbCr10BiPlanarFullRange: (deep, full) = (true, true)
        default: return nil
        }
        guard CVPixelBufferGetPlaneCount(pb) == 2, CVPixelBufferLockBaseAddress(pb, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(pb, 0), let c = CVPixelBufferGetBaseAddressOfPlane(pb, 1) else { return nil }
        let yw = CVPixelBufferGetWidthOfPlane(pb, 0), yh = CVPixelBufferGetHeightOfPlane(pb, 0), ys = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let cw = CVPixelBufferGetWidthOfPlane(pb, 1), ch = CVPixelBufferGetHeightOfPlane(pb, 1), cs = CVPixelBufferGetBytesPerRowOfPlane(pb, 1)
        guard yw > 32, yh > 18, cw > 16, ch > 9 else { return nil }
        // Ten bits lie in the upper part of two bytes: the second byte is enough.
        let step = deep ? 2 : 1, off = deep ? 1 : 0
        var out = [UInt8](repeating: 0, count: w * h * 3)
        for r in 0..<h {
            for k in 0..<w {
                var sy = 0, sb = 0, sr = 0
                for q in 0..<4 {
                    let fx = (Double(k) + (q & 1 == 0 ? 0.28 : 0.72)) / Double(w), fy = (Double(r) + (q < 2 ? 0.28 : 0.72)) / Double(h)
                    sy += Int(y.load(fromByteOffset: Int(fy * Double(yh)) * ys + Int(fx * Double(yw)) * step + off, as: UInt8.self))
                    let at = Int(fy * Double(ch)) * cs + Int(fx * Double(cw)) * 2 * step
                    sb += Int(c.load(fromByteOffset: at + off, as: UInt8.self))
                    sr += Int(c.load(fromByteOffset: at + step + off, as: UInt8.self))
                }
                let l = full ? Double(sy) / 4 : (Double(sy) / 4 - 16) * 1.1644, s = full ? 1.0 : 1.1384
                let b = (Double(sb) / 4 - 128) * s, v = (Double(sr) / 4 - 128) * s, i = (r * w + k) * 3
                out[i] = UInt8(max(0, min(255, l + 1.5748 * v)))
                out[i + 1] = UInt8(max(0, min(255, l - 0.1873 * b - 0.4681 * v)))
                out[i + 2] = UInt8(max(0, min(255, l + 1.8556 * b)))
            }
        }
        return out
    }

    /// The light round a picture: its colours at the nearest edge, falling away to nothing `reach` further out.
    static func light(_ spots: [UInt8], size: CGSize, reach: CGFloat, gain: Float = 0.5, fade: Float = 2.5) -> CGImage? {
        guard spots.count == w * h * 3, size.width > reach * 2 + 20, size.height > reach * 2 + 20 else { return nil }
        // Neighbours run into each other, so nothing sharp from the picture shows in its light.
        var c = spots.map { Float($0) / 255 }
        for _ in 0..<5 {
            let a = c
            for r in 0..<h { for k in 0..<w { for p in 0..<3 {
                var s: Float = 0, n: Float = 0
                for dr in -1...1 { for dk in -1...1 {
                    let rr = r + dr, kk = k + dk
                    guard rr >= 0, rr < h, kk >= 0, kk < w else { continue }
                    let g: Float = dr == 0 && dk == 0 ? 2 : 1
                    s += a[(rr * w + kk) * 3 + p] * g; n += g
                } }
                c[(r * w + k) * 3 + p] = s / n
            } } }
        }
        let W = 72, H = max(24, Int(72 * size.height / size.width))
        let sx = Float(size.width) / Float(W), sy = Float(size.height) / Float(H), far = Float(reach)
        let pw = Float(size.width) - far * 2, ph = Float(size.height) - far * 2
        var px = [UInt8](repeating: 0, count: W * H * 4)
        for j in 0..<H {
            for i in 0..<W {
                let x = (Float(i) + 0.5) * sx - far, y = (Float(j) + 0.5) * sy - far
                let ox = max(0, max(-x, x - pw)), oy = max(0, max(-y, y - ph))
                let d = min(1, (ox * ox + oy * oy).squareRoot() / far)
                guard d < 1 else { continue }
                let u = max(0, min(1, x / pw)) * Float(w - 1), v = max(0, min(1, y / ph)) * Float(h - 1)
                let u0 = min(w - 2, Int(u)), v0 = min(h - 2, Int(v)), fu = u - Float(u0), fv = v - Float(v0)
                func at(_ p: Int) -> Float {
                    let a = c[(v0 * w + u0) * 3 + p], b = c[(v0 * w + u0 + 1) * 3 + p], e = c[((v0 + 1) * w + u0) * 3 + p], g = c[((v0 + 1) * w + u0 + 1) * 3 + p]
                    return (a * (1 - fu) + b * fu) * (1 - fv) + (e * (1 - fu) + g * fu) * fv
                }
                var r = at(0), g = at(1), b = at(2)
                // A little richer than the picture, as light on a dark wall is.
                let grey = 0.2126 * r + 0.7152 * g + 0.0722 * b
                r = max(0, min(1, grey + (r - grey) * 1.2)); g = max(0, min(1, grey + (g - grey) * 1.2)); b = max(0, min(1, grey + (b - grey) * 1.2))
                let fall = powf(1 - d, fade) * gain * 255, o = (j * W + i) * 4
                // As see-through as it's dark: light only ever adds.
                px[o] = UInt8(r * fall); px[o + 1] = UInt8(g * fall); px[o + 2] = UInt8(b * fall); px[o + 3] = UInt8(max(r, max(g, b)) * fall)
            }
        }
        guard let data = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Lies behind the place of the picture and reaches further out on every side.
struct RoomLight: UIViewRepresentable {
    @EnvironmentObject var model: AppModel
    var reach: CGFloat = 120
    /// Behind the picture that fills the width of an upright phone, rather than behind the small one on a page.
    var large = false
    func makeUIView(context: Context) -> RoomLightView { RoomLightView(reach, large: large) }
    func updateUIView(_ v: RoomLightView, context: Context) {
        v.reach = reach
        v.wanted = model.settings.roomLight && model.player != nil && model.playerMini != large
    }
}

final class RoomLightView: UIView {
    var wanted = false { didSet { if wanted != oldValue { look() } } }
    /// Changes with the size of the picture, when an iPad is turned for one. The view's own size follows.
    var reach: CGFloat
    private let light = CALayer(), large: Bool
    private var timer: Timer?
    private weak var engine: RiggyEngine?
    private static let every = 0.6

    init(_ reach: CGFloat, large: Bool) {
        self.reach = reach; self.large = large
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        light.opacity = 0
        layer.addSublayer(light)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard light.frame != bounds else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true); light.frame = bounds; CATransaction.commit()
        // Another size is another light: the one that's there was made for the old one.
        if wanted { look() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { engine?.light(self, wants: false); engine = nil; return }
        let t = Timer(timeInterval: Self.every, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func look() {
        let now = RiggyEngine.showing
        if now !== engine { engine?.light(self, wants: false); engine = now }
        let on = wanted && window != nil && !ProcessInfo.processInfo.isLowPowerModeEnabled && UIApplication.shared.applicationState != .background
        engine?.light(self, wants: on)
        CATransaction.begin(); CATransaction.setAnimationDuration(Self.every); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        if on, let s = engine?.spots, let img = Spots.light(s, size: bounds.size, reach: reach, gain: large ? 0.68 : 0.5, fade: large ? 2.1 : 2.5) {
            // One picture's light runs into the next.
            let a = CABasicAnimation(keyPath: "contents")
            a.fromValue = light.contents ?? img; a.toValue = img; a.duration = Self.every
            light.contents = img
            light.add(a, forKey: "contents")
            light.opacity = 1
        } else if light.opacity != 0 { light.opacity = 0 }
        CATransaction.commit()
    }
}
