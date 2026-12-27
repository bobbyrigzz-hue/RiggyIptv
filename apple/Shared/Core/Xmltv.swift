import Foundation

/// Reads a guide in the XMLTV format, by the byte, and writes down what's wanted of it. Apple's XMLParser makes objects of
/// everything there is, which takes many times as long: a provider's guide can be two hundred megabytes.
final class XmltvReader {
    private let from: Int, to: Int, most: Int
    private let into: GuideWriter
    /// Whether a channel's programmes are kept, by its id and its names.
    private let wanted: (String, [String]) -> Bool
    private let going: () -> Bool

    /// Channels by their id: the number in the guide that's being written, or -1.
    private var known: [String: Int32] = [:]
    /// Programmes come one channel after the other, so it's nearly always the same one again.
    private var lastId: [UInt8] = [], last: Int32 = -1
    private var titleText: [UInt8] = [], wordText: [UInt8] = [], once: [UInt8] = []
    /// Only when it isn't UTF-8.
    private var encoding: String.Encoding?

    private var b: UnsafeMutablePointer<UInt8>
    private var room: Int
    private var have = 0
    private var ended = false

    init(now: Int, keepBeforeMs: Int = 3 * 3_600_000, keepAfterMs: Int = 8 * Catchup.dayMs, maxProgrammes: Int = 2_000_000, into: GuideWriter,
         buffer: Int = 1 << 20, wanted: @escaping (String, [String]) -> Bool, isActive: @escaping () -> Bool = { true }) {
        from = now - keepBeforeMs
        to = now + keepAfterMs
        most = maxProgrammes
        self.into = into
        self.wanted = wanted
        going = isActive
        room = max(64, buffer)
        b = .allocate(capacity: room)
    }

    deinit { b.deallocate() }

    /// `more` puts the next bytes into the room it's given and says how many; none means that was all.
    /// What comes back is something to tell about the guide, if there is.
    func read(_ more: (UnsafeMutableBufferPointer<UInt8>) throws -> Int) throws -> String {
        var first = true, seen = false
        while true {
            if !going() { throw CancellationError() }
            while have < room, !ended {
                let n = try more(UnsafeMutableBufferPointer(start: b + have, count: room - have))
                if n <= 0 { ended = true } else { have += n }
            }
            if first {
                first = false
                try begin()
            }
            let used = scan()
            seen = seen || started
            if into.count >= most { return "The TV guide is very large; only its first \(most.formatted()) programmes were kept." }
            if ended { break }
            if used == 0, have == room {
                // One element that's longer than all the room there is.
                if room >= 64 << 20 { break }
                let bigger = UnsafeMutablePointer<UInt8>.allocate(capacity: room * 2)
                memcpy(bigger, b, have)
                b.deallocate()
                b = bigger; room *= 2
            } else if used > 0 {
                memmove(b, b + used, have - used)
                have -= used
            }
        }
        if !started { throw UserFacingError("The guide file isn't valid XMLTV.") }
        return whole ? "" : "The guide file is damaged part-way through; \(into.count.formatted()) programmes were loaded."
    }

    /// Something of a guide was there, and its end was.
    private var started = false, whole = false

    /// Which letters it's written in.
    private func begin() throws {
        if have > 1, (b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF) { throw UserFacingError("The guide file is written in a way that isn't supported (UTF-16).") }
        let head = String(decoding: UnsafeBufferPointer(start: b, count: min(have, 200)), as: UTF8.self).lowercased()
        guard let r = head.range(of: "encoding=") else { return }
        let name = head[r.upperBound...].dropFirst().prefix { $0 != "\"" && $0 != "'" }
        switch name {
        case "iso-8859-1", "latin1", "windows-1252", "cp1252", "iso-8859-15": encoding = .windowsCP1252
        case "iso-8859-2": encoding = .isoLatin2
        case "windows-1250", "cp1250": encoding = .windowsCP1250
        case "windows-1251", "cp1251": encoding = .windowsCP1251
        case "windows-1253", "cp1253", "iso-8859-7": encoding = .windowsCP1253
        case "windows-1254", "cp1254", "iso-8859-9": encoding = .windowsCP1254
        default: break
        }
    }

    // MARK: finding things

    private func find(_ c: UInt8, _ i: Int) -> Int? {
        guard i < have, let q = memchr(b + i, Int32(c), have - i) else { return nil }
        return q.assumingMemoryBound(to: UInt8.self) - b
    }

    /// Whether these letters stand at a place, whatever their case.
    private func says(_ word: StaticString, _ i: Int) -> Bool {
        let n = word.utf8CodeUnitCount, w = word.utf8Start
        guard i + n <= have else { return false }
        for k in 0..<n where b[i + k] | 0x20 != w[k] | 0x20 { return false }
        return true
    }

    /// Whether a tag of this name begins here: "<title" and not "<titles".
    private func opens(_ word: StaticString, _ i: Int) -> Bool {
        let e = i + 1 + word.utf8CodeUnitCount
        return says(word, i + 1) && e < have && (b[e] <= 32 || b[e] == 62 || b[e] == 47)
    }
    private func closes(_ word: StaticString, _ i: Int) -> Bool { i + 1 < have && b[i + 1] == 47 && says(word, i + 2) }

    /// The ">" of the tag that begins here. There may be others between quotes.
    private func end(_ i: Int) -> Int? {
        var k = i + 1, q: UInt8 = 0
        while k < have {
            let c = b[k]
            if q != 0 { if c == q { q = 0 } } else if c == 34 || c == 39 { q = c } else if c == 62 { return k }
            k += 1
        }
        return nil
    }

    /// Past "<!-- … -->", "<![CDATA[ … ]]>", "<!DOCTYPE …>" or "<? … ?>".
    private func past(_ i: Int) -> Int? {
        func after(_ word: StaticString, _ from: Int) -> Int? {
            let n = word.utf8CodeUnitCount, w = word.utf8Start
            var k = from
            while let q = find(w[0], k) {
                if q + n > have { return nil }
                if memcmp(b + q, w, n) == 0 { return q + n }
                k = q + 1
            }
            return nil
        }
        if says("<!--", i) { return after("-->", i + 4) }
        if says("<![cdata[", i) { return after("]]>", i + 9) }
        if b[i + 1] == 63 { return after("?>", i + 2) }
        // A document type can have declarations of its own inside.
        guard let e = find(62, i) else { return nil }
        if let s = find(91, i), s < e { return after("]", s).flatMap { find(62, $0) }.map { $0 + 1 } }
        return e + 1
    }

    // MARK: going through it

    /// Reads as far as everything has arrived, and says how far that was.
    private func scan() -> Int {
        var i = 0
        while into.count < most {
            guard let t = find(60, i) else { return have }
            // Enough to see what it is.
            if t + 12 > have, !ended { return t }
            guard t + 1 < have else { return t }
            let next: Int?
            if b[t + 1] == 33 || b[t + 1] == 63 { next = past(t) }
            else if opens("programme", t) { started = true; next = programme(t) }
            else if opens("channel", t) { started = true; next = channel(t) }
            else {
                if opens("tv", t) { started = true } else if closes("tv", t) { whole = true }
                next = t + 1
            }
            guard let n = next else { return ended ? have : t }
            i = n
        }
        return i
    }

    /// The value of each attribute between two places.
    private func attributes(_ i: Int, _ e: Int, _ each: (_ name: Range<Int>, _ value: Range<Int>) -> Void) {
        var k = i
        while k < e {
            while k < e, b[k] <= 32 || b[k] == 47 { k += 1 }
            let n = k
            while k < e, b[k] != 61, b[k] > 32 { k += 1 }
            let name = n..<k
            while k < e, b[k] <= 32 || b[k] == 61 { k += 1 }
            guard k < e, b[k] == 34 || b[k] == 39 else { if k == n { k += 1 }; continue }
            let q = b[k], v = k + 1
            k = v
            while k < e, b[k] != q { k += 1 }
            each(name, v..<k)
            k += 1
        }
    }

    private func channel(_ i: Int) -> Int? {
        guard let head = end(i) else { return nil }
        var id = 0..<0, names: [String] = [], k = head + 1
        attributes(i + 8, head) { n, v in if n.count == 2, says("id", n.lowerBound) { id = v } }
        if b[head - 1] != 47 {
            while true {
                guard let t = find(60, k), t + 10 < have || ended else { return nil }
                if closes("channel", t) { guard let e = find(62, t) else { return nil }; k = e + 1; break }
                if opens("display-name", t) {
                    guard let (text, after) = content("display-name", t) else { return nil }
                    decode(text, &titleText, line: true)
                    if !titleText.isEmpty { names.append(String(decoding: titleText, as: UTF8.self)) }
                    k = after
                } else if t + 1 < have, b[t + 1] == 33 { guard let e = past(t) else { return nil }; k = e }
                // The next one has begun: this one was never closed.
                else if opens("channel", t) || opens("programme", t) { k = t; break }
                else { k = t + 1 }
            }
        }
        decode(id, &titleText, line: true)
        let name = String(decoding: titleText, as: UTF8.self).lowercased()
        if !name.isEmpty { known[name] = wanted(name, names) ? into.channel(name, called: names) : -1; lastId = [] }
        return k
    }

    private func programme(_ i: Int) -> Int? {
        guard let head = end(i) else { return nil }
        var id = 0..<0, starts = 0..<0, stops = 0..<0
        attributes(i + 10, head) { n, v in
            switch n.count {
            case 5: if says("start", n.lowerBound) { starts = v }
            case 4: if says("stop", n.lowerBound) { stops = v }
            case 7: if says("channel", n.lowerBound) { id = v }
            default: break
            }
        }
        let start = time(starts)
        var stop = time(stops)
        if stop <= start { stop = start + 30 * 60_000 }
        let number = start > 0 && stop > from && start < to ? number(id) : -1
        if b[head - 1] == 47 { return head + 1 }
        var k = head + 1, title: Range<Int>?, words: Range<Int>?
        while true {
            guard let t = find(60, k), t + 11 < have || ended else { return nil }
            if closes("programme", t) { guard let e = find(62, t) else { return nil }; k = e + 1; break }
            if number >= 0, title == nil, opens("title", t) {
                guard let c = content("title", t) else { return nil }
                title = c.0; k = c.1
            } else if number >= 0, words == nil, opens("desc", t) {
                guard let c = content("desc", t) else { return nil }
                words = c.0; k = c.1
            } else if t + 1 < have, b[t + 1] == 33 { guard let e = past(t) else { return nil }; k = e }
            else if opens("programme", t) || closes("tv", t) { k = t; break }
            else { k = t + 1 }
        }
        if number >= 0, let title {
            decode(title, &titleText, line: true)
            if titleText.isEmpty { return k }
            decode(words ?? 0..<0, &wordText, line: false)
            titleText.withUnsafeBufferPointer { t in wordText.withUnsafeBufferPointer { w in into.add(number, from: start, to: stop, title: t, words: w) } }
        }
        return k
    }

    /// What stands between a tag and its end, and where it goes on after that.
    private func content(_ word: StaticString, _ i: Int) -> (Range<Int>, Int)? {
        guard let head = end(i) else { return nil }
        if b[head - 1] == 47 { return (head..<head, head + 1) }
        var k = head + 1
        while true {
            guard let t = find(60, k), t + 14 < have || ended else { return nil }
            if closes(word, t) { return find(62, t).map { (head + 1..<t, $0 + 1) } }
            if t + 1 < have, b[t + 1] == 33 { guard let e = past(t) else { return nil }; k = e; continue }
            // Never closed: what follows isn't part of it.
            if closes("programme", t) || closes("channel", t) || opens("programme", t) { return (head + 1..<t, t) }
            k = t + 1
        }
    }

    private func number(_ r: Range<Int>) -> Int32 {
        if r.count == lastId.count, !r.isEmpty, memcmp(b + r.lowerBound, lastId, r.count) == 0 { return last }
        decode(r, &titleText, line: true)
        let id = String(decoding: titleText, as: UTF8.self).lowercased()
        // Not declared, or only after its programmes: the id alone decides.
        let n = known[id] ?? (!id.isEmpty && wanted(id, []) ? into.channel(id) : -1)
        known[id] = n
        lastId = Array(UnsafeBufferPointer(start: b + r.lowerBound, count: r.count)); last = n
        return n
    }

    // MARK: letters

    /// The text at a place as it's meant: without tags, with "&amp;" as "&", and nothing around it.
    private func decode(_ r: Range<Int>, _ out: inout [UInt8], line: Bool) {
        out.removeAll(keepingCapacity: true)
        if r.isEmpty { return }
        let end = min(r.upperBound, r.lowerBound + 16_000)
        var plain = true
        for i in r.lowerBound..<end where b[i] == 38 || b[i] == 60 { plain = false; break }
        if plain { out.append(contentsOf: UnsafeBufferPointer(start: b + r.lowerBound, count: end - r.lowerBound)) } else {
            var i = r.lowerBound
            while i < end {
                let c = b[i]
                if c == 60 {
                    if says("<![cdata[", i) {
                        let close = past(i) ?? end
                        out.append(contentsOf: UnsafeBufferPointer(start: b + i + 9, count: max(0, min(close - 3, end) - i - 9)))
                        i = close
                    } else { i = (find(62, i) ?? end) + 1 }
                } else if c == 38 { i = Self.entity(b, i, end, &out) } else { out.append(c); i += 1 }
            }
            // Some guides are written twice over: "Tom &amp;amp; Jerry".
            if out.contains(38) {
                swap(&once, &out)
                out.removeAll(keepingCapacity: true)
                once.withUnsafeBufferPointer { o in
                    var i = 0
                    while i < o.count { if o[i] == 38 { i = Self.entity(o.baseAddress!, i, o.count, &out) } else { out.append(o[i]); i += 1 } }
                }
            }
        }
        if let encoding, out.contains(where: { $0 > 127 }), let s = String(bytes: out, encoding: encoding) { out = Array(s.utf8) }
        tidy(&out, line)
    }

    /// "&amp;" and the like: puts the letter there and says where it goes on.
    private static func entity(_ b: UnsafePointer<UInt8>, _ i: Int, _ end: Int, _ out: inout [UInt8]) -> Int {
        var e = i + 1
        while e < end, e - i < 12, b[e] != 59 { e += 1 }
        guard e < end, b[e] == 59, e > i + 1 else { out.append(38); return i + 1 }
        if b[i + 1] == 35 {
            let hex = b[i + 2] | 0x20 == 120
            let digits = String(decoding: UnsafeBufferPointer(start: b + i + (hex ? 3 : 2), count: max(0, e - i - (hex ? 3 : 2))), as: UTF8.self)
            guard let n = UInt32(digits, radix: hex ? 16 : 10), n > 0, let u = UnicodeScalar(n) else { out.append(38); return i + 1 }
            out.append(contentsOf: Array(String(Character(u)).utf8))
            return e + 1
        }
        switch String(decoding: UnsafeBufferPointer(start: b + i + 1, count: e - i - 1), as: UTF8.self) {
        case "amp": out.append(38)
        case "lt": out.append(60)
        case "gt": out.append(62)
        case "quot": out.append(34)
        case "apos": out.append(39)
        case "nbsp": out.append(32)
        default: out.append(38); return i + 1
        }
        return e + 1
    }

    /// No spaces around it, and in a title no line ends or rows of spaces either.
    private func tidy(_ t: inout [UInt8], _ line: Bool) {
        while let c = t.last, c <= 32 { t.removeLast() }
        var a = 0
        while a < t.count, t[a] <= 32 { a += 1 }
        if a > 0 { t.removeFirst(a) }
        guard line else { return }
        var n = 0, space = false
        for i in 0..<t.count {
            let c = t[i]
            if c <= 32 { if !space { t[n] = 32; n += 1 }; space = true } else { t[n] = c; n += 1; space = false }
        }
        t.removeLast(t.count - n)
    }

    /// "20240101203000 +0100"; seconds, offset and the space may be missing. 0 if it isn't a time.
    private func time(_ r: Range<Int>) -> Int { XmltvTime.parse(UnsafeBufferPointer(start: b + r.lowerBound, count: r.count)) }
}

enum XmltvTime {
    private static func days(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let y2 = m <= 2 ? y - 1 : y
        let era = (y2 >= 0 ? y2 : y2 - 399) / 400
        let yoe = y2 - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func parse(_ text: String) -> Int { Array(text.utf8).withUnsafeBufferPointer(parse) }

    /// Asked twice for every programme of a guide, and those have millions: only sums, nothing is made.
    static func parse(_ b: UnsafeBufferPointer<UInt8>) -> Int {
        var i = 0
        while i < b.count, b[i] <= 32 { i += 1 }
        let from = i
        while i < b.count, b[i] >= 48, b[i] <= 57 { i += 1 }
        let n = i - from
        guard n >= 12 else { return 0 }
        func num(_ at: Int, _ len: Int) -> Int {
            var v = 0
            for k in (from + at)..<(from + at + len) { v = v * 10 + Int(b[k] - 48) }
            return v
        }
        let sec = n >= 14 ? num(12, 2) : 0
        var ms = ((days(num(0, 4), num(4, 2), num(6, 2)) * 24 + num(8, 2)) * 60 + num(10, 2)) * 60_000 + sec * 1000
        while i < b.count, b[i] <= 32 { i += 1 }
        if i + 5 <= b.count, b[i] == 43 || b[i] == 45, ((i + 1)...(i + 4)).allSatisfy({ b[$0] >= 48 && b[$0] <= 57 }) {
            func d(_ k: Int) -> Int { Int(b[i + k] - 48) }
            let offset = ((d(1) * 10 + d(2)) * 60 + d(3) * 10 + d(4)) * 60_000
            ms = b[i] == 43 ? ms - offset : ms + offset
        }
        return ms
    }
}
