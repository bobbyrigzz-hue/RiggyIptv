// What's to be seen after a damaged picture in HEVC when Apple's decoder is simply given the ones after it: how far each is from what it
// should be, and a few of them as files. Arguments: where the files go, and the .ts file.
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO

setvbuf(stdout, nil, _IOLBF, 0)
PhoneDecoder.patience = 3
let folder = CommandLine.arguments[1], path = CommandLine.arguments[2]

/// The brightness of a picture, every point.
func bright(_ pb: CVPixelBuffer) -> (w: Int, h: Int, d: [UInt8]) {
    CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), p = CVPixelBufferGetBaseAddressOfPlane(pb, 0)!
    let f = CVPixelBufferGetPixelFormatType(pb), deep = f == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
    var out = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { out[y * w + x] = p.load(fromByteOffset: y * row + (deep ? x * 2 + 1 : x), as: UInt8.self) } }
    return (w, h, out)
}
func keep(_ a: (w: Int, h: Int, d: [UInt8]), _ name: String) {
    let c = CGContext(data: nil, width: a.w, height: a.h, bitsPerComponent: 8, bytesPerRow: a.w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    a.d.withUnsafeBytes { c.data!.copyMemory(from: $0.baseAddress!, byteCount: a.d.count) }
    let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: folder + "/" + name + ".jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, c.makeImage()!, nil); CGImageDestinationFinalize(to)
}
/// Every picture that's made of them, by its place, and what the decoder said to the others.
func all(_ units: [Unit]) -> (made: [Int: (w: Int, h: Int, d: [UInt8])], said: [(Int, Int32)]) {
    var sets = Hevc.Sets(), dec: PhoneDecoder?, made: [Int: (w: Int, h: Int, d: [UInt8])] = [:], said: [(Int, Int32)] = []
    func take(_ wait: Double) { for m in dec?.take(wait: wait) ?? [] { if let p = m.picture { made[Int((m.at * 100).rounded())] = bright(p) } else { said.append((m.number, m.error)) } } }
    for u in units {
        let l = looked(u); for r in l.sets where !u.hurt || !sets.isComplete { sets.take(Array(u.d[r])) }
        if dec == nil { dec = PhoneDecoder(sets) }
        guard let d = dec else { print("no decoder"); break }
        _ = u.d.withUnsafeBufferPointer { d.give($0.baseAddress!, l, at: u.at, hurt: u.hurt) }
        take(0); while d.underWay >= 4, !d.isStuck { take(0.02) }
    }
    let t = now(); while let d = dec, d.underWay > 0, now() - t < 5 { take(0.02) }
    dec?.leave(wait: 2)
    return (made, said)
}

let whole = pictures(path), right = all(whole), kinds = whole.map { looked($0) }
print("\(whole.count) pictures, \(right.made.count) made, it said \(right.said.count) times that it couldn't")
print("the kinds of the first 60: " + kinds.prefix(60).map { "\($0.kind)" }.joined(separator: " "))
let keys = kinds.indices.filter { kinds[$0].isKey }
print("key pictures: \(keys)")
/// A picture that others need, a few after the third key picture; one that none needs; that key picture; and the one where another scene begins.
let needed = (keys[2] + 3..<keys[3]).first { !kinds[$0].isSpare && !kinds[$0].isAside }!, spare = (keys[2] + 3..<keys[3]).first { kinds[$0].isSpare && !kinds[$0].isAside }
for (name, n) in [("needed", needed), ("spare", spare ?? -1), ("key", keys[2]), ("scene", keys[keys.count / 2])] where n >= 0 {
    let u = pictures(path, hit: [n]), got = all(u), at = u[n].at
    print("== \(name): picture \(n), kind \(kinds[n].kind), damaged: \(u.indices.filter { u[$0].hurt }), it said \(got.said.map { "\($0.0): \($0.1)" })")
    var far: [String] = [], worst = (0.0, 0), missing = 0
    for t in right.made.keys.sorted() where Double(t) / 100 > at - 0.3 && Double(t) / 100 < at + 2.6 {
        guard let a = right.made[t] else { continue }
        guard let b = got.made[t] else { far.append("--"); missing += 1; continue }
        var sum = 0
        for i in stride(from: 0, to: a.d.count, by: 3) { sum += abs(Int(a.d[i]) - Int(b.d[i])) }
        let mean = Double(sum) / Double(a.d.count / 3); far.append(String(format: "%.1f", mean)); if mean > worst.0 { worst = (mean, t) }
    }
    print("   how far from what it should be (0 to 255): " + far.joined(separator: " "))
    let place = Double(worst.1) / 100
    print(String(format: "   %d missing, the worst is %.1f at %.2f, the damaged one at %.2f", missing, worst.0, place, at))
    let soon = Int((at * 100).rounded()) + 20, later = soon + 40, times: [Int] = [worst.1, soon, later]
    for (k, t) in times.enumerated() {
        let near = got.made.keys.min { abs($0 - t) < abs($1 - t) }!
        if let a = right.made[near], let b = got.made[near] { keep(a, "\(name)-\(k)-right"); keep(b, "\(name)-\(k)-shown") }
    }
}
print("done")
