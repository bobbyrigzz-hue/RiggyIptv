#if os(iOS)
import Accelerate
import CoreImage
import ImageIO
import SwiftUI
import UIKit

/// Fetches posters and pictures and finishes them the way a film is finished: cut to exactly the size
/// they're shown at (which is what makes them crisp), sharpened, and given a light colour grade.
final class Darkroom {
    static let shared = Darkroom()

    private let done = NSCache<NSString, UIImage>()
    private let lights = NSCache<NSString, UIColor>()
    /// A few at a time, so a fast scroll through thousands of posters stays smooth.
    private let bench: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 3; q.qualityOfService = .userInitiated; return q }()

    private init() { done.totalCostLimit = 110 << 20; lights.countLimit = 200 }

    private static func key(_ url: String, _ px: CGSize, _ fit: Bool) -> NSString { "\(Int(px.width))x\(Int(px.height))\(fit ? "f" : "") \(url)" as NSString }

    func finished(_ url: String, px: CGSize, fit: Bool) -> UIImage? { done.object(forKey: Self.key(url, px, fit)) }

    func picture(_ url: String, px: CGSize, fit: Bool) async -> UIImage? {
        if let i = finished(url, px: px, fit: fit) { return i }
        guard px.width > 1, px.height > 1 else { return nil }
        var data: Data?
        // The film database that most providers link to has every picture in several sizes.
        if !fit, let better = Self.larger(url, width: px.width) { data = await Self.fetch(better) }
        if data == nil, !Task.isCancelled { data = await Self.fetch(url) }
        guard let data, !Task.isCancelled else { return nil }
        let img: UIImage? = await withCheckedContinuation { c in
            bench.addOperation { c.resume(returning: autoreleasepool { Self.develop(data, px, fit) }) }
        }
        if let img { done.setObject(img, forKey: Self.key(url, px, fit), cost: Int(img.size.width * img.size.height * img.scale * img.scale * 4)) }
        return img
    }

    private static func fetch(_ s: String) async -> Data? {
        guard let u = URL(string: s) else { return nil }
        guard let (d, r) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 30)) else { return nil }
        if let h = r as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { return nil }
        return d.isEmpty ? nil : d
    }

    /// The address of a sharper version, when the linked one is smaller than it's shown.
    static func larger(_ url: String, width: CGFloat) -> String? {
        guard url.contains("image.tmdb.org/t/p/w"), let r = url.range(of: #"/t/p/w\d+[a-z0-9_]*/"#, options: .regularExpression) else { return nil }
        let have = Int(url[r].dropFirst(6).prefix { $0.isNumber }) ?? 0
        guard Double(have) < width * 0.9, let want = [500, 780, 1280].first(where: { Double($0) >= width * 0.9 }) ?? Optional(1280), want > have else { return nil }
        return url.replacingCharacters(in: r, with: "/t/p/w\(want)/")
    }

    private static func develop(_ data: Data, _ px: CGSize, _ fit: Bool) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w > 0, h > 0 else { return nil }
        let k = fit ? min(px.width / w, px.height / h) : max(px.width / w, px.height / h)
        let longest = Int((max(w, h) * min(1, k)).rounded(.up))
        guard let cut = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                     kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: max(1, longest)] as CFDictionary) else { return nil }
        // Logos keep their own colours and see-through edges.
        if fit { return UIImage(cgImage: cut) }
        return grade(cut, enlarge: k > 1.15 ? min(k, 2.2) : 1).map { UIImage(cgImage: $0) } ?? UIImage(cgImage: cut)
    }

    /// Sharpness, a little more colour and a soft film curve. Done on the processor in a few milliseconds.
    private static func grade(_ cut: CGImage, enlarge: Double) -> CGImage? {
        let w = Int(Double(cut.width) * enlarge), h = Int(Double(cut.height) * enlarge), row = w * 4
        guard w > 2, h > 2, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let px = ctx.data else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let spare = malloc(row * h) else { return nil }
        defer { free(spare) }
        var a = vImage_Buffer(data: px, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: row)
        var b = vImage_Buffer(data: spare, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: row)
        // Each point against its neighbours. An enlarged picture needs a little more.
        let edge: Int16 = enlarge > 1 ? -7 : -5, corner: Int16 = enlarge > 1 ? -4 : -2
        let kernel: [Int16] = [corner, edge, corner, edge, 64 - 4 * edge - 4 * corner, edge, corner, edge, corner]
        guard vImageConvolve_ARGB8888(&a, &b, nil, 0, 0, kernel, 3, 3, 64, nil, vImage_Flags(kvImageEdgeExtend)) == kvImageNoError else { return nil }
        let s = 1.07, l = [0.2126, 0.7152, 0.0722]
        var m = [Int16](repeating: 0, count: 16)
        for i in 0..<3 { for j in 0..<3 { m[i * 4 + j] = Int16(((1 - s) * l[i] + (i == j ? s : 0)) * 256) } }
        m[15] = 256
        guard vImageMatrixMultiply_ARGB8888(&b, &a, m, 256, nil, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        _ = vImageTableLookUp_ARGB8888(&a, &a, curve, curve, curve, same, vImage_Flags(kvImageNoFlags))
        return ctx.makeImage()
    }

    private static let same = (0...255).map { UInt8($0) }
    private static let curve: [UInt8] = (0...255).map { v in
        let x = Double(v) / 255, c = x * x * (3 - 2 * x)
        return UInt8(max(0, min(255, (x * 0.78 + c * 0.22) * 255)))
    }

    private let soft = CIContext(options: [.useSoftwareRenderer: false, .priorityRequestLow: true])

    /// A picture far out of focus: its light without its shapes. Made once and small, so nothing has to be blurred while it moves.
    func softened(_ url: String) async -> UIImage? {
        let key = "soft \(url)" as NSString
        if let i = done.object(forKey: key) { return i }
        guard XtreamUrls.hasScheme(url), let img = await picture(url, px: CGSize(width: 120, height: 180), fit: false), let cg = img.cgImage else { return nil }
        let made: UIImage? = await withCheckedContinuation { c in
            bench.addOperation { [soft] in
                let i = CIImage(cgImage: cg), out = i.clampedToExtent().applyingGaussianBlur(sigma: 15).cropped(to: i.extent)
                c.resume(returning: soft.createCGImage(out, from: i.extent).map { UIImage(cgImage: $0) })
            }
        }
        if let made { done.setObject(made, forKey: key, cost: 120 * 180 * 4) }
        return made
    }

    /// The colour a picture would throw on the wall.
    func light(of url: String) async -> UIColor? {
        if let c = lights.object(forKey: url as NSString) { return c }
        guard XtreamUrls.hasScheme(url), let img = await picture(url, px: CGSize(width: 60, height: 90), fit: false), let cg = img.cgImage else { return nil }
        let n = 16
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var r = 0.0, g = 0.0, b = 0.0, sum = 0.0
        for k in 0..<(n * n) {
            let c = (Double(px[k * 4]) / 255, Double(px[k * 4 + 1]) / 255, Double(px[k * 4 + 2]) / 255)
            let hi = max(c.0, c.1, c.2), weight = pow(hi - min(c.0, c.1, c.2), 1.5) * hi + 0.002
            r += c.0 * weight; g += c.1 * weight; b += c.2 * weight; sum += weight
        }
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0
        UIColor(red: r / sum, green: g / sum, blue: b / sum, alpha: 1).getHue(&hue, saturation: &sat, brightness: &bri, alpha: nil)
        let c = UIColor(hue: hue, saturation: min(0.85, sat * 1.15), brightness: min(0.55, max(0.28, bri * 0.8)), alpha: 1)
        lights.setObject(c, forKey: url as NSString)
        return c
    }
}

/// The colours of a picture, as a soft light behind something.
struct SoftPicture: View {
    let url: String
    @State private var image: UIImage?
    var body: some View {
        Color.clear
            .overlay { if let image { Image(uiImage: image).resizable().interpolation(.high).scaledToFill().transition(.opacity) } }
            .clipped()
            .allowsHitTesting(false).accessibilityHidden(true)
            .task(id: url) {
                let i = await Darkroom.shared.softened(url)
                withAnimation(.easeOut(duration: 0.4)) { image = i }
            }
    }
}

/// A picture from the internet at exactly the size it's given, coming into focus when it arrives.
struct FinishedPicture<Fallback: View>: View {
    let url: String
    let fit: Bool
    let size: CGSize
    @ViewBuilder let fallback: () -> Fallback
    @Environment(\.displayScale) private var scale
    @State private var arrived: (key: String, image: UIImage)?
    @State private var sharp = true

    var body: some View {
        let px = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let key = "\(url) \(px.width) \(px.height)"
        let image = arrived.flatMap { $0.key == key ? $0.image : nil } ?? Darkroom.shared.finished(url, px: px, fit: fit)
        ZStack {
            if image == nil || !sharp { fallback() }
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                    // Only large pictures come into focus; a wall of posters just fades in.
                    .blur(radius: sharp || fit || size.width < 220 ? 0 : 9)
                    .opacity(sharp ? 1 : 0)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: key) {
            if Darkroom.shared.finished(url, px: px, fit: fit) != nil { return }
            guard let i = await Darkroom.shared.picture(url, px: px, fit: fit), !Task.isCancelled else { return }
            sharp = false
            arrived = (key, i)
            withAnimation(.easeOut(duration: fit ? 0.2 : 0.45)) { sharp = true }
        }
    }
}
#endif
