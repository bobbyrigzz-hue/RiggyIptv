import Foundation
import Compression

/// A file's bytes, piece by piece, and unpacked on the way when it's a .gz: a guide is never in memory as a whole.
final class Unpacked {
    private let d: NSData
    private let p: UnsafePointer<UInt8>
    private var at = 0
    private let zipped: Bool
    private var stream: UnsafeMutablePointer<compression_stream>?
    private var broken = false
    /// Where the one that's being unpacked begins, and how much came out of it so far.
    private var began = 0
    private var made: UInt32 = 0

    init(_ url: URL) throws {
        guard let d = try? NSData(contentsOf: url, options: .alwaysMapped) else { throw UserFacingError("The guide file couldn't be opened.") }
        self.d = d
        p = d.bytes.assumingMemoryBound(to: UInt8.self)
        zipped = d.length > 18 && p[0] == 0x1f && p[1] == 0x8b
        if zipped { try part() }
    }

    deinit { close() }

    private func close() {
        guard let s = stream else { return }
        compression_stream_destroy(s)
        s.deallocate()
        stream = nil
    }

    /// Passes over what a .gz says about itself.
    private func part() throws {
        guard at + 18 < d.length, p[at + 2] == 8 else { throw UserFacingError("The guide file is compressed in a format that isn't supported.") }
        let flags = p[at + 3]
        at += 10
        if flags & 4 != 0 { at += 2 + (Int(p[at]) | Int(p[at + 1]) << 8) }
        for f: UInt8 in [8, 16] where flags & f != 0 { while at < d.length, p[at] != 0 { at += 1 }; at += 1 }
        if flags & 2 != 0 { at += 2 }
        guard at < d.length else { throw UserFacingError("The guide file is damaged.") }
        let s = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        guard compression_stream_init(s, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) != COMPRESSION_STATUS_ERROR else {
            s.deallocate()
            throw UserFacingError("The guide file couldn't be decompressed.")
        }
        s.pointee.src_ptr = p + at
        s.pointee.src_size = d.length - at
        stream = s
        began = at; made = 0
    }

    /// Files that were put one after the other are one. Each ends with how long it was, and then the next begins. The system
    /// reads ahead, so where it says that it stopped can be further on than where this one ended.
    private func after(_ stopped: Int) -> Int? {
        var q = max(began + 8, stopped - 4_000_000)
        let last = min(d.length - 18, stopped + 64)
        while q <= last {
            guard let hit = memchr(p + q, 0x1f, last - q + 1) else { return nil }
            q = UnsafeRawPointer(p).distance(to: UnsafeRawPointer(hit))
            if p[q + 1] == 0x8b, p[q + 2] == 8, (0..<4).allSatisfy({ p[q - 4 + $0] == UInt8(truncatingIfNeeded: made >> (8 * UInt32($0))) }) { return q }
            q += 1
        }
        return nil
    }

    /// Fills the room it's given as far as it can, and says how far that was; 0 at the end.
    func next(_ room: UnsafeMutableBufferPointer<UInt8>) throws -> Int {
        guard let to = room.baseAddress, room.count > 0 else { return 0 }
        if !zipped {
            let n = min(room.count, d.length - at)
            if n > 0 { memcpy(to, p + at, n); at += n }
            return n
        }
        while let s = stream, !broken {
            s.pointee.dst_ptr = to
            s.pointee.dst_size = room.count
            let status = compression_stream_process(s, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
            let n = room.count - s.pointee.dst_size
            made &+= UInt32(truncatingIfNeeded: n)
            if status == COMPRESSION_STATUS_END {
                let stopped = d.length - s.pointee.src_size
                close()
                if let q = after(stopped) { at = q; try part() }
                if n > 0 { return n }
                continue
            }
            // It was cut off, or something is wrong from here on: what came before is still good.
            if status == COMPRESSION_STATUS_ERROR || n == 0 { broken = true }
            return n
        }
        return 0
    }
}

enum EpgMatcher {
    private static let quality: Set<String> = ["fhd", "uhd", "hd", "sd", "4k", "hevc", "h265", "1080p", "720p", "backup", "raw"]

    /// "UK: BBC One HD" -> "bbcone", so playlist and guide names can be compared. A playlist can have sixty thousand names,
    /// so this goes through each of them once, by hand.
    static func normalize(_ name: String) -> String {
        if name.utf8.allSatisfy({ $0 < 0x80 }) {
            return joined(name.utf8.lazy.map { (65...90).contains($0) ? UInt32($0 | 0x20) : UInt32($0) }) { _ in false }
        }
        // Greek, Arabic or Cyrillic names, and raised letters: "ΑΝΤ1 ᴴᴰ" is "αντ1".
        let s = Names.simple(name).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        return joined(s.unicodeScalars.lazy.map(\.value)) { UnicodeScalar($0).map { $0.properties.isAlphabetic || $0.properties.numericType != nil } ?? false }
    }

    private static func joined<S: Sequence>(_ letters: S, _ other: (UInt32) -> Bool) -> String where S.Element == UInt32 {
        let s = Array(letters)
        var out = String.UnicodeScalarView(), word = String.UnicodeScalarView()
        func close() {
            if !word.isEmpty, !quality.contains(String(word)) { out.append(contentsOf: word) }
            word.removeAll(keepingCapacity: true)
        }
        func add(_ c: UInt32) { if let u = UnicodeScalar(c) { word.append(u) } }
        for c in s[afterPrefix(s)...] {
            switch c {
            case 97...122, 48...57: add(c)
            case 38: "and".unicodeScalars.forEach { word.append($0) }
            case 43: "plus".unicodeScalars.forEach { word.append($0) }
            default: if c > 127, other(c) { add(c) } else { close() }
            }
        }
        close()
        return String(out)
    }

    /// Where a name begins after "|uk| ", "[uk] ", "uk: ", "uk| " or "uk - ".
    private static func afterPrefix(_ s: [UInt32]) -> Int {
        var i = 0
        func at(_ k: Int) -> UInt32 { k < s.count ? s[k] : 0 }
        func space(_ c: UInt32) -> Bool { c == 32 || (9...13).contains(c) || c == 0xA0 }
        func letter(_ c: UInt32) -> Bool { (97...122).contains(c) }
        while space(at(i)) { i += 1 }
        let from = i, c = at(i)
        if c == 124 || c == 91 {
            let end: UInt32 = c == 124 ? 124 : 93
            i += 1
            let inside = i
            while i - inside < 6, letter(at(i)) || (48...57).contains(at(i)) || at(i) == 32 { i += 1 }
            if i == inside || at(i) != end { return from }
            i += 1
            while space(at(i)) { i += 1 }
            return i
        }
        while letter(at(i)) { i += 1 }
        guard (2...3).contains(i - from) else { return from }
        let letters = i
        while space(at(i)) { i += 1 }
        switch at(i) {
        case 58, 124: i += 1
        case 45: if i > letters, space(at(i + 1)) { i += 1 } else { return from }
        default: return from
        }
        while space(at(i)) { i += 1 }
        return i
    }

    /// Whether a channel of a guide belongs to one of the playlist's, by its id or one of its names.
    static func wantedPredicate(_ channels: [Channel]) -> (String, [String]) -> Bool {
        let ids = Set(channels.lazy.map { $0.epgId.trimmed.lowercased() }.filter { !$0.isEmpty })
        let names = Set(channels.lazy.map { normalize($0.name) }.filter { !$0.isEmpty })
        return { id, display in ids.contains(id) || display.contains { names.contains(normalize($0)) } }
    }

    /// Which channel of the guide each of the playlist's is.
    static func match(_ channels: [Channel], _ epg: EpgData) -> [String: Int] {
        var byName: [String: Int] = [:]
        // In the guide's own order, so it's always the same one that a name belongs to.
        for n in epg.all.sorted() {
            for name in epg.names(n) {
                let k = normalize(name)
                if !k.isEmpty && byName[k] == nil { byName[k] = n }
            }
        }
        var out: [String: Int] = [:]
        out.reserveCapacity(channels.count)
        for ch in channels {
            let id = ch.epgId.trimmed.lowercased()
            if !id.isEmpty, let n = epg.number(id) { out[ch.id] = n }
            else if !byName.isEmpty, let n = byName[normalize(ch.name)] { out[ch.id] = n }
        }
        return out
    }

    /// Current and next programme at `now`.
    static func nowNext(_ list: [Programme]?, now: Int) -> (Programme?, Programme?) {
        guard let list, !list.isEmpty else { return (nil, nil) }
        var lo = 0, hi = list.count - 1, idx = list.count
        while lo <= hi {
            let mid = (lo + hi) / 2
            if list[mid].stop > now { idx = mid; hi = mid - 1 } else { lo = mid + 1 }
        }
        if idx >= list.count { return (nil, nil) }
        let cur: Programme? = list[idx].isOn(at: now) ? list[idx] : nil
        let next: Programme? = cur != nil ? (idx + 1 < list.count ? list[idx + 1] : nil) : list[idx]
        return (cur, next)
    }
}
