import Foundation

/// Whether a piece of Dolby Digital sound (AC-3 or E-AC-3) came whole. Each carries a sum over everything in it.
///
/// It has to be asked: a decoder that's given a damaged piece makes something of it all the same, and that can be a beep ten times as
/// loud as what's on.
struct Dolby {
    /// Every piece in `p`; nil if there's nothing that can be told.
    static func whole(_ p: UnsafePointer<UInt8>, count: Int) -> Bool? {
        var at = 0, any = false
        while at + 7 < count {
            guard p[at] == 0x0B, p[at + 1] == 0x77 else { return any ? (count - at < 16) : nil }
            guard let size = size(p + at) else { return false }
            guard at + size <= count else { return false }
            var sum: UInt16 = 0
            for i in (at + 2)..<(at + size) { sum = (sum << 8) ^ table[Int(UInt8(sum >> 8) ^ p[i])] }
            if sum != 0 { return false }
            any = true; at += size
        }
        return any ? true : nil
    }

    /// How long the piece that begins here is, by what it says itself.
    private static func size(_ p: UnsafePointer<UInt8>) -> Int? {
        let kind = p[5] >> 3
        if kind > 10 { return kind <= 16 ? ((Int(p[2] & 7) << 8 | Int(p[3])) + 1) * 2 : nil }
        let rate = p[4] >> 6, code = Int(p[4] & 63)
        guard rate < 3, code < 38 else { return nil }
        let k = kilobits[code / 2]
        return 2 * (rate == 0 ? 2 * k : rate == 1 ? k * 960 / 441 + (code & 1) : 3 * k)
    }
    private static let kilobits = [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512, 576, 640]
    private static let table: [UInt16] = (0..<256).map { n in (0..<8).reduce(UInt16(n) << 8) { v, _ in v & 0x8000 != 0 ? v << 1 ^ 0x8005 : v << 1 } }

    /// Some send a wrong sum with every piece. It counts once one was right, and not any more when hardly any is.
    private(set) var counts = false
    private var wrong = 0.0
    /// Whether to play this piece, for what its sum says.
    mutating func plays(_ whole: Bool?) -> Bool {
        guard let whole else { return true }
        if whole { counts = true }
        wrong += ((whole ? 0 : 1) - wrong) * 0.08
        if wrong > 0.7 { counts = false }
        return whole || !counts
    }
}
