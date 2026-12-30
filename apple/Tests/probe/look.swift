// What's to be seen after a damaged picture in HEVC when Apple's decoder is simply given the ones after it: how far each is from what it
// should be, and a few of them as files. Arguments: where the files go, and the .ts file.
import CoreMedia
import CoreVideo
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
PhoneDecoder.patience = 3
let folder = CommandLine.arguments[1], path = CommandLine.arguments[2]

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
for (name, n, given) in [("needed", needed, true), ("needed-left", needed, false), ("spare-left", spare ?? -1, false), ("key", keys[2], true), ("key-left", keys[2], false), ("scene-left", keys[keys.count / 2], false)] where n >= 0 {
    let u = pictures(path, hit: [n]), got = all(given ? u : u.filter { !$0.hurt }), at = u[n].at
    print("== \(name): picture \(n), kind \(kinds[n].kind), damaged: \(u.indices.filter { u[$0].hurt }), it said \(got.said.map { "\($0.0): \($0.1)" })")
    var far: [String] = [], worst = (0.0, 0), missing = 0
    for t in right.made.keys.sorted() where Double(t) / 100 > at - 0.3 && Double(t) / 100 < at + 2.6 {
        guard let a = right.made[t] else { continue }
        guard let b = got.made[t] else { far.append("--"); missing += 1; continue }
        let mean = distance(a.d, b.d); far.append(String(format: "%.1f", mean)); if mean > worst.0 { worst = (mean, t) }
    }
    print("   how far from what it should be (0 to 255): " + far.joined(separator: " "))
    let place = Double(worst.1) / 100
    print(String(format: "   %d missing, the worst is %.1f at %.2f, the damaged one at %.2f", missing, worst.0, place, at))
    let soon = Int((at * 100).rounded()) + 20, later = soon + 40, times: [Int] = [worst.1, soon, later]
    for (k, t) in times.enumerated() {
        let near = got.made.keys.min { abs($0 - t) < abs($1 - t) }!
        if let a = right.made[near], let b = got.made[near] { keep(a, "\(name)-\(k)-right", in: folder); keep(b, "\(name)-\(k)-shown", in: folder) }
    }
}
print("done")
