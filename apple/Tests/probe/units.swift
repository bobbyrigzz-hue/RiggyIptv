// What the probes about damaged pictures share: the pictures in a .ts file, whole or with parts of them lost on the way.
import CoreVideo
import Foundation
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
struct Random { var s: UInt64; mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 33) / Double(1 << 31) } }

/// A picture as it came, and whether a part of it was lost on the way.
struct Unit { var d: [UInt8]; var at: Double; var hurt: Bool }

/// The pictures in a .ts file. `lose`: so many of its packets never come; `hit`: or one in the middle of these pictures. `spoil`: they
/// come all right, but with something else in them.
func pictures(_ path: String, lose: Double = 0, seed: UInt64 = 1, hit: Set<Int> = [], spoil: Bool = false) -> [Unit] {
    var d = [UInt8](FileManager.default.contents(atPath: path)!), n = d.count / 188
    var count: [Int: Int] = [:]
    for i in 0..<n { count[Int(d[i * 188 + 1] & 31) << 8 | Int(d[i * 188 + 2]), default: 0] += 1 }
    let pid = count.filter { $0.key != 8191 }.max { $0.value < $1.value }!.key
    var r = Random(s: seed), out: [Unit] = []
    // In the middle of the picture itself: before it there can be notes that nobody misses.
    let sizes = hit.isEmpty ? [] : pictures(path).map(\.d.count)
    for i in 0..<n {
        let p = i * 188
        guard Int(d[p + 1] & 31) << 8 | Int(d[p + 2]) == pid else { continue }
        if i > 1500, r.next() < lose {
            if !out.isEmpty { out[out.count - 1].hurt = true }
            if !spoil { continue }
            for k in 60..<100 { d[p + k] = UInt8(r.next() * 255) }
        }
        var a = p + 4
        if d[p + 3] & 0x20 != 0 { a += 1 + Int(d[a]) }
        guard d[p + 3] & 0x10 != 0, a < p + 188 else { continue }
        if d[p + 1] & 0x40 != 0 {
            let b = a + 9
            var t = 0
            if d[a + 7] & 0x80 != 0 { t = Int(d[b] >> 1 & 7) << 30 | Int(d[b + 1]) << 22 | Int(d[b + 2] >> 1) << 15 | Int(d[b + 3]) << 7 | Int(d[b + 4] >> 1) }
            out.append(Unit(d: [], at: Double(t) / 90000, hurt: false))
            a = b + Int(d[a + 8])
        }
        if hit.contains(out.count - 1), d[p + 1] & 0x40 == 0, !out[out.count - 1].hurt, out[out.count - 1].d.count > sizes[out.count - 1] / 2 { out[out.count - 1].hurt = true; continue }
        if !out.isEmpty { out[out.count - 1].d += d[a..<p + 188] }
    }
    return out
}
func looked(_ u: Unit) -> Hevc.Look { u.d.withUnsafeBufferPointer { Hevc.look($0.baseAddress!, Hevc.parts($0.baseAddress!, u.d.count, lengthSize: 0)) } }

/// The brightness of a picture, every point.
func bright(_ pb: CVPixelBuffer) -> (w: Int, h: Int, d: [UInt8]) {
    CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), p = CVPixelBufferGetBaseAddressOfPlane(pb, 0)!
    let f = CVPixelBufferGetPixelFormatType(pb), deep = f == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
    var out = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { out[y * w + x] = p.load(fromByteOffset: y * row + (deep ? x * 2 + 1 : x), as: UInt8.self) } }
    return (w, h, out)
}
/// How far two of them are from each other, from 0 to 255.
func distance(_ a: [UInt8], _ b: [UInt8]) -> Double {
    guard a.count == b.count, !a.isEmpty else { return 255 }
    var sum = 0
    for i in stride(from: 0, to: a.count, by: 3) { sum += abs(Int(a[i]) - Int(b[i])) }
    return Double(sum) / Double(a.count / 3)
}
/// A picture as a file, in grey.
func keep(_ a: (w: Int, h: Int, d: [UInt8]), _ name: String, in folder: String) {
    #if canImport(ImageIO)
    let c = CGContext(data: nil, width: a.w, height: a.h, bitsPerComponent: 8, bytesPerRow: a.w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    a.d.withUnsafeBytes { c.data!.copyMemory(from: $0.baseAddress!, byteCount: a.d.count) }
    let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: folder + "/" + name + ".jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, c.makeImage()!, nil); CGImageDestinationFinalize(to)
    #endif
}
