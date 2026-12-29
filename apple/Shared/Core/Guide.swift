import Foundation

// The TV guide on the phone's storage. A guide for thousands of channels is far more than an app should keep in its
// memory, so it's written down as it arrives, and what's on is read from there when a page asks for it.
//
//   header      64 bytes: what it is, for which playlist, when it was made, and where the tables begin
//   texts       two bytes for the length, then UTF-8
//   channels    id, names, first programme, how many           16 bytes each
//   programmes  start and end in seconds, title, description   16 bytes each, by channel and then by time

private let guideMagic: Int32 = 0x3247_4752, guideHead = 64, guideRow = 16

/// Writes a guide. The texts go straight to the file; only numbers are kept until the end.
final class GuideWriter {
    let url: URL
    private let out: UnsafeMutablePointer<FILE>
    private var at = guideHead
    private var ids: [String] = [], numbers: [String: Int32] = [:], called: [Int32] = []
    private var of: [Int32] = [], start: [Int32] = [], stop: [Int32] = [], title: [Int32] = [], words: [Int32] = []
    /// Titles and descriptions come again and again: each is written once.
    private var known: [UInt64: Int32] = [:]
    private var open = true
    /// How much room there is for titles, and for descriptions, which go without first.
    private let titleRoom: Int, wordRoom: Int
    var count: Int { of.count }

    init(_ url: URL, room: Int = 160 << 20) throws {
        guard let f = fopen(url.path, "wb") else { throw UserFacingError("The TV guide couldn't be saved. There may be no room left on this device.") }
        self.url = url; out = f; titleRoom = room; wordRoom = room / 5 * 4
        setvbuf(f, nil, Int32(_IOFBF), 1 << 18)
        put([UInt8](repeating: 0, count: guideHead))
    }

    deinit { if open { fclose(out) } }

    private func put(_ b: [UInt8]) { b.withUnsafeBufferPointer { put($0) } }
    private func put(_ b: UnsafeBufferPointer<UInt8>) { if let p = b.baseAddress, !b.isEmpty { fwrite(p, 1, b.count, out) } }

    private func text(_ b: UnsafeBufferPointer<UInt8>, room: Int) -> Int32 {
        if b.isEmpty || at > room { return 0 }
        var n = min(b.count, 4_000)
        // Not in the middle of a letter.
        while n < b.count, n > 0, b[n] & 0xC0 == 0x80 { n -= 1 }
        var h: UInt64 = 14_695_981_039_346_656_037
        for i in 0..<n { h = (h ^ UInt64(b[i])) &* 1_099_511_628_211 }
        if let k = known[h] { return k }
        let here = Int32(at)
        put([UInt8(n >> 8), UInt8(n & 255)])
        put(UnsafeBufferPointer(rebasing: b[0..<n]))
        at += n + 2
        if known.count > 400_000 { known.removeAll(keepingCapacity: true) }
        known[h] = here
        return here
    }
    private func text(_ s: String) -> Int32 { Array(s.utf8).withUnsafeBufferPointer { text($0, room: .max) } }

    /// The number of a channel in this guide.
    func channel(_ id: String, called names: [String] = []) -> Int32 {
        let n: Int32
        if let k = numbers[id] { n = k } else { n = Int32(ids.count); numbers[id] = n; ids.append(id); called.append(0) }
        if !names.isEmpty { called[Int(n)] = text(names.joined(separator: "\n")) }
        return n
    }

    func add(_ channel: Int32, from: Int, to: Int, title t: UnsafeBufferPointer<UInt8>, words w: UnsafeBufferPointer<UInt8>) {
        of.append(channel)
        start.append(Int32(clamping: from / 1000)); stop.append(Int32(clamping: to / 1000))
        title.append(text(t, room: titleRoom)); words.append(text(w, room: wordRoom))
    }

    /// Puts everything in order and completes the file.
    func finish(madeAt: Int, key: Int32, warning: String) throws {
        let warn = text(warning), idTexts = ids.map { text($0) }
        let c = ids.count, n = of.count
        // By channel: how many each has gives where each begins.
        var many = [Int](repeating: 0, count: c), first = [Int](repeating: 0, count: c)
        for x in of { many[Int(x)] += 1 }
        if c > 1 { for i in 1..<c { first[i] = first[i - 1] + many[i - 1] } }
        var order = [Int](repeating: 0, count: n), next = first
        for i in 0..<n { let x = Int(of[i]); order[next[x]] = i; next[x] += 1 }
        var channels: [Int32] = [], rows: [Int32] = [], last: Int32 = 0
        channels.reserveCapacity(c * 4); rows.reserveCapacity(n * 4)
        for x in 0..<c {
            let a = first[x], b = a + many[x]
            // By time: guides are nearly in order already.
            if b - a > 1 {
                for i in (a + 1)..<b {
                    let v = order[i]
                    var j = i - 1
                    while j >= a, start[order[j]] > start[v] { order[j + 1] = order[j]; j -= 1 }
                    order[j + 1] = v
                }
            }
            let begin = rows.count / 4
            for i in a..<b {
                let v = order[i]
                // The same one twice, as when a channel is listed twice.
                if rows.count / 4 > begin, rows[rows.count - 4] == start[v] { continue }
                // One that runs into the next ends where that begins.
                if rows.count / 4 > begin, rows[rows.count - 3] > start[v] { rows[rows.count - 3] = start[v] }
                rows += [start[v], stop[v], title[v], words[v]]
                last = max(last, stop[v])
            }
            channels += [idTexts[x], called[x], Int32(begin), Int32(rows.count / 4 - begin)]
        }
        while at % 4 != 0 { put([0] as [UInt8]); at += 1 }
        let channelsAt = at, rowsAt = at + channels.count * 4
        func write(_ a: [Int32]) { a.withUnsafeBytes { if let p = $0.baseAddress, !$0.isEmpty { fwrite(p, 1, $0.count, out) } } }
        write(channels); write(rows)
        fseek(out, 0, SEEK_SET)
        write([guideMagic, key, Int32(clamping: madeAt / 1000), Int32(c), Int32(channelsAt), Int32(rows.count / 4), Int32(rowsAt), last, warn])
        open = false
        if ferror(out) != 0 { fclose(out); throw UserFacingError("The TV guide couldn't be saved. There may be no room left on this device.") }
        if fclose(out) != 0 { throw UserFacingError("The TV guide couldn't be saved. There may be no room left on this device.") }
    }

    func drop() { if open { open = false; fclose(out) }; try? FileManager.default.removeItem(at: url) }
}

/// A guide that was written down. It's looked up in the file, which the system reads as needed.
final class EpgData: @unchecked Sendable {
    private let file: NSData
    private let p: UnsafeRawPointer
    let key: Int32
    /// When it came from the provider.
    let madeAt: Int
    /// When the last programme of all ends.
    let until: Int
    let programmeCount: Int
    let warning: String
    private let channels: Int, channelsAt: Int, rowsAt: Int
    /// The channels that have programmes, by their XMLTV id in small letters.
    private let numbers: [String: Int]
    private final class Kept { let list: [Programme]; init(_ l: [Programme]) { list = l } }
    private let kept = NSCache<NSNumber, Kept>()

    var isEmpty: Bool { numbers.isEmpty }

    /// All of it is so many milliseconds later than the file says.
    private let shift: Int

    /// Nothing when there is none, or when it's damaged.
    init?(_ url: URL, shift: Int = 0) {
        guard let d = try? NSData(contentsOf: url, options: .alwaysMapped), d.length >= guideHead else { return nil }
        let p = d.bytes, size = d.length
        func n(_ i: Int) -> Int { Int(p.loadUnaligned(fromByteOffset: i * 4, as: Int32.self)) }
        let channels = n(3), channelsAt = n(4), rows = n(5), rowsAt = n(6)
        guard p.loadUnaligned(as: Int32.self) == guideMagic, channels >= 0, rows >= 0, channelsAt >= guideHead,
              rowsAt == channelsAt + channels * guideRow, rowsAt + rows * guideRow == size else { return nil }
        file = d; self.p = p
        key = Int32(truncatingIfNeeded: n(1)); madeAt = n(2) * 1000; until = n(7) * 1000 + shift; programmeCount = rows
        self.shift = shift
        self.channels = channels; self.channelsAt = channelsAt; self.rowsAt = rowsAt
        warning = Self.text(p, Int32(truncatingIfNeeded: n(8)), channelsAt)
        var all: [String: Int] = [:]
        all.reserveCapacity(channels)
        for c in 0..<channels {
            let o = channelsAt + c * guideRow
            let first = Int(p.loadUnaligned(fromByteOffset: o + 8, as: Int32.self)), many = Int(p.loadUnaligned(fromByteOffset: o + 12, as: Int32.self))
            guard first >= 0, many >= 0, first + many <= rows else { return nil }
            if many > 0 { all[Self.text(p, p.loadUnaligned(fromByteOffset: o, as: Int32.self), channelsAt)] = c }
        }
        numbers = all
        kept.countLimit = 500
    }

    private static func text(_ p: UnsafeRawPointer, _ at: Int32, _ end: Int) -> String {
        let o = Int(at)
        guard o >= guideHead, o + 2 <= end else { return "" }
        let n = Int(p.load(fromByteOffset: o, as: UInt8.self)) << 8 | Int(p.load(fromByteOffset: o + 1, as: UInt8.self))
        return o + 2 + n <= end ? String(decoding: UnsafeRawBufferPointer(start: p + o + 2, count: n), as: UTF8.self) : ""
    }
    private func text(_ at: Int32) -> String { Self.text(p, at, channelsAt) }
    private func cell(_ channel: Int, _ i: Int) -> Int32 { p.loadUnaligned(fromByteOffset: channelsAt + channel * guideRow + i * 4, as: Int32.self) }
    private func row(_ r: Int, _ i: Int) -> Int32 { p.loadUnaligned(fromByteOffset: rowsAt + r * guideRow + i * 4, as: Int32.self) }
    /// When a programme begins (0) or ends (1).
    private func time(_ r: Int, _ i: Int) -> Int { Int(row(r, i)) * 1000 + shift }
    private func range(_ channel: Int) -> Range<Int> {
        guard channel >= 0, channel < channels else { return 0..<0 }
        let first = Int(cell(channel, 2))
        return first..<(first + Int(cell(channel, 3)))
    }
    private func programme(_ r: Int, _ id: String) -> Programme {
        Programme(channelId: id, start: time(r, 0), stop: time(r, 1), title: text(row(r, 2)), description: text(row(r, 3)))
    }

    /// The number of a channel that has programmes.
    func number(_ id: String) -> Int? { numbers[id] }
    var all: [Int] { Array(numbers.values) }
    func names(_ channel: Int) -> [String] { text(cell(channel, 1)).split(separator: "\n").map(String.init) }

    /// When the first programme of a channel begins and its last one ends.
    func span(_ channel: Int) -> (from: Int, to: Int)? {
        let rows = range(channel)
        return rows.isEmpty ? nil : (time(rows.lowerBound, 0), time(rows.upperBound - 1, 1))
    }

    /// Everything on a channel, by time.
    func list(_ channel: Int) -> [Programme] {
        let k = NSNumber(value: channel)
        if let l = kept.object(forKey: k) { return l.list }
        let rows = range(channel)
        if rows.isEmpty { return [] }
        let id = text(cell(channel, 0)), l = rows.map { programme($0, id) }
        kept.setObject(Kept(l), forKey: k)
        return l
    }
    func list(_ id: String) -> [Programme] { numbers[id].map { list($0) } ?? [] }

    /// The first programme of a channel that ends after `t`.
    private func after(_ t: Int, _ rows: Range<Int>) -> Int {
        var lo = rows.lowerBound, hi = rows.upperBound
        while lo < hi { let mid = (lo + hi) / 2; if time(mid, 1) > t { hi = mid } else { lo = mid + 1 } }
        return lo
    }

    /// The current and the next programme, and nothing else is read.
    func nowNext(_ channel: Int, now: Int) -> (Programme?, Programme?) {
        let rows = range(channel), i = after(now, rows)
        guard i < rows.upperBound else { return (nil, nil) }
        let id = text(cell(channel, 0)), a = programme(i, id)
        if !a.isOn(at: now) { return (nil, a) }
        return (a, i + 1 < rows.upperBound ? programme(i + 1, id) : nil)
    }

    /// The programmes between two times whose title `fits`. A title is only looked at once, however often it's on.
    func find(_ channel: Int, from: Int, to: Int, known: inout [Int32: Bool], _ fits: (String) -> Bool) -> [Programme] {
        let rows = range(channel)
        var out: [Programme] = [], i = after(from, rows)
        while i < rows.upperBound, time(i, 0) < to {
            let t = row(i, 2)
            let ok: Bool
            if let k = known[t] { ok = k } else { ok = fits(text(t)); known[t] = ok }
            if ok { out.append(programme(i, text(cell(channel, 0)))) }
            i += 1
        }
        return out
    }
}
