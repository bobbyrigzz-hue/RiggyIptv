import Foundation
import Compression

/// Guide data kept in memory: programmes per XMLTV channel id (lower-case) and the channels' display names.
struct EpgData {
    var programmes: [String: [Programme]]
    var channelNames: [String: [String]]
    var warning: String = ""
    var programmeCount: Int { programmes.values.reduce(0) { $0 + $1.count } }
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

    /// Parses "20240101203000 +0100" (seconds, offset and the space are optional). Returns 0 if invalid.
    static func parse(_ text: String) -> Int {
        let b = Array(text.trimmed.utf8)
        var n = 0
        while n < b.count, b[n] >= 48, b[n] <= 57 { n += 1 }
        guard n >= 12 else { return 0 }
        func num(_ from: Int, _ len: Int) -> Int {
            var v = 0
            for i in from..<(from + len) { v = v * 10 + Int(b[i] - 48) }
            return v
        }
        let sec = n >= 14 ? num(12, 2) : 0
        var ms = ((days(num(0, 4), num(4, 2), num(6, 2)) * 24 + num(8, 2)) * 60 + num(10, 2)) * 60_000 + sec * 1000
        var i = n
        while i < b.count, b[i] == 32 { i += 1 }
        if i + 5 <= b.count, b[i] == 43 || b[i] == 45 {
            let digits = b[(i + 1)..<(i + 5)]
            if digits.allSatisfy({ $0 >= 48 && $0 <= 57 }) {
                let hh = num(i + 1, 2), mm = num(i + 3, 2)
                let offset = (hh * 60 + mm) * 60_000
                ms = b[i] == 43 ? ms - offset : ms + offset
            }
        }
        return ms
    }
}

enum Gzip {
    static func isGzip(_ url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        let d = h.readData(ofLength: 2)
        return d.count == 2 && d[d.startIndex] == 0x1f && d[d.startIndex + 1] == 0x8b
    }

    /// Decompresses a .gz file to `dst` in chunks, so large guides never sit in memory twice.
    static func gunzip(_ src: URL, to dst: URL) throws {
        let data = try Data(contentsOf: src, options: .mappedIfSafe)
        let bytes = [UInt8](data.prefix(64 * 1024))
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else {
            throw UserFacingError("The guide file is compressed in a format that isn't supported.")
        }
        let flags = bytes[3]
        var pos = 10
        if flags & 4 != 0, pos + 2 <= bytes.count { pos += 2 + (Int(bytes[pos]) | Int(bytes[pos + 1]) << 8) }
        if flags & 8 != 0 { while pos < bytes.count && bytes[pos] != 0 { pos += 1 }; pos += 1 }
        if flags & 16 != 0 { while pos < bytes.count && bytes[pos] != 0 { pos += 1 }; pos += 1 }
        if flags & 2 != 0 { pos += 2 }
        guard pos < data.count else { throw UserFacingError("The guide file is damaged.") }

        FileManager.default.createFile(atPath: dst.path, contents: nil)
        let out = try FileHandle(forWritingTo: dst)
        defer { try? out.close() }

        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) != COMPRESSION_STATUS_ERROR else {
            throw UserFacingError("The guide file couldn't be decompressed.")
        }
        defer { compression_stream_destroy(stream) }

        let bufSize = 256 * 1024
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bufSize)
        defer { buf.deallocate() }

        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.pointee.src_ptr = UnsafePointer(base + pos)
            stream.pointee.src_size = raw.count - pos
            stream.pointee.dst_ptr = buf
            stream.pointee.dst_size = bufSize
            var status = COMPRESSION_STATUS_OK
            repeat {
                status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                if status == COMPRESSION_STATUS_ERROR {
                    throw UserFacingError("The guide file is damaged.")
                }
                let produced = bufSize - stream.pointee.dst_size
                if produced > 0 { out.write(Data(bytes: buf, count: produced)) }
                stream.pointee.dst_ptr = buf
                stream.pointee.dst_size = bufSize
                // Trailing bytes (CRC, size) remain once the deflate stream ends.
                if status == COMPRESSION_STATUS_OK && stream.pointee.src_size == 0 && produced == 0 { break }
            } while status == COMPRESSION_STATUS_OK
        }
    }
}

/// Streaming XMLTV reader. Only channels accepted by `wanted` are kept, and only programmes in the window.
final class XmltvParser: NSObject, XMLParserDelegate {
    private let from: Int
    private let to: Int
    private let maxProgrammes: Int
    private let wanted: (String, [String]) -> Bool
    private let isActive: () -> Bool

    private var programmes: [String: [Programme]] = [:]
    private var channelNames: [String: [String]] = [:]
    private var wantedIds = Set<String>()
    private var rejectedIds = Set<String>()
    private var count = 0
    private var warning = ""
    private var stopped = false
    private var cancelled = false

    private var inChannel = false
    private var channelId = ""
    private var names: [String] = []
    private var progChannel = ""
    private var progStart = 0
    private var progStop = 0
    private var keepProg = false
    private var title: String?
    private var desc: String?
    private var capture: String?
    private var captureTag = ""

    init(now: Int, keepBeforeMs: Int = 3 * 3_600_000, keepAfterMs: Int = 36 * 3_600_000, maxProgrammes: Int = 120_000,
         wanted: @escaping (String, [String]) -> Bool, isActive: @escaping () -> Bool = { true }) {
        from = now - keepBeforeMs
        to = now + keepAfterMs
        self.maxProgrammes = maxProgrammes
        self.wanted = wanted
        self.isActive = isActive
    }

    func parse(fileAt url: URL) throws -> EpgData {
        guard let stream = InputStream(url: url) else { throw UserFacingError("The guide file couldn't be opened.") }
        let parser = XMLParser(stream: stream)
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        let ok = parser.parse()
        if cancelled { throw CancellationError() }
        if !ok && !stopped {
            if count == 0 { throw UserFacingError("The guide file isn't valid XMLTV.") }
            warning = "The guide file is damaged part-way through; \(count) programmes were loaded."
        }
        var sorted: [String: [Programme]] = [:]
        for (k, v) in programmes { sorted[k] = v.sorted { $0.start < $1.start } }
        return EpgData(programmes: sorted, channelNames: channelNames, warning: warning)
    }

    private func isWanted(_ id: String) -> Bool {
        if wantedIds.contains(id) { return true }
        if rejectedIds.contains(id) { return false }
        let ok = wanted(id, [])
        if ok { wantedIds.insert(id) } else { rejectedIds.insert(id) }
        return ok
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
        switch elementName.lowercased() {
        case "channel":
            inChannel = true
            channelId = (attributes["id"] ?? "").trimmed.lowercased()
            names = []
        case "display-name":
            if inChannel { capture = ""; captureTag = "display-name" }
        case "programme":
            if !isActive() { cancelled = true; stopped = true; parser.abortParsing(); return }
            progChannel = (attributes["channel"] ?? "").trimmed.lowercased()
            progStart = XmltvTime.parse(attributes["start"] ?? "")
            progStop = XmltvTime.parse(attributes["stop"] ?? "")
            if progStop <= progStart { progStop = progStart + 30 * 60_000 }
            keepProg = progStart > 0 && progStop > from && progStart < to && isWanted(progChannel)
            title = nil; desc = nil
        case "title":
            if keepProg && title == nil { capture = ""; captureTag = "title" }
        case "desc":
            if keepProg && desc == nil { capture = ""; captureTag = "desc" }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if let c = capture, c.count < 2000 { capture = c + string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let tag = elementName.lowercased()
        if let c = capture, tag == captureTag {
            let text = c.trimmed
            switch tag {
            case "display-name": if !text.isEmpty { names.append(text) }
            case "title": title = text
            case "desc": desc = text
            default: break
            }
            capture = nil
        }
        switch tag {
        case "channel":
            inChannel = false
            if !channelId.isEmpty {
                if wanted(channelId, names) { wantedIds.insert(channelId); channelNames[channelId] = names }
                else { rejectedIds.insert(channelId) }
            }
        case "programme":
            if keepProg, let t = title, !t.isBlank {
                programmes[progChannel, default: []].append(
                    Programme(channelId: progChannel, start: progStart, stop: progStop, title: t, description: desc ?? ""))
                count += 1
                if count >= maxProgrammes {
                    warning = "The guide is very large; only the first \(maxProgrammes) programmes were loaded."
                    stopped = true
                    parser.abortParsing()
                }
            }
            keepProg = false
        default: break
        }
    }
}

enum EpgMatcher {
    private static let prefixRx = Rx("^\\s*(\\|[a-z0-9 ]{1,6}\\||\\[[a-z0-9 ]{1,6}\\]|[a-z]{2,3}\\s*[:|]|[a-z]{2,3}\\s+-\\s+)\\s*")
    private static let qualityRx = Rx("\\b(fhd|uhd|hd|sd|4k|hevc|h265|1080p|720p|backup|raw)\\b")
    private static let nonAlnumRx = Rx("[^a-z0-9]+")

    /// "UK: BBC One HD" -> "bbcone", so playlist and guide names can be compared.
    static func normalize(_ name: String) -> String {
        var s = name.lowercased().trimmed
        s = prefixRx.replace(s, with: "")
        s = s.replacingOccurrences(of: "&", with: "and").replacingOccurrences(of: "+", with: "plus")
        s = qualityRx.replace(s, with: " ")
        return nonAlnumRx.replace(s, with: "")
    }

    static func wantedPredicate(_ channels: [Channel]) -> (String, [String]) -> Bool {
        let ids = Set(channels.map { $0.epgId.trimmed.lowercased() }.filter { !$0.isEmpty })
        let names = Set(channels.map { normalize($0.name) }.filter { !$0.isEmpty })
        return { id, display in ids.contains(id) || display.contains { names.contains(normalize($0)) } }
    }

    /// Maps each playlist channel id to an XMLTV channel id that has programmes.
    static func match(_ channels: [Channel], _ epg: EpgData) -> [String: String] {
        var byName: [String: String] = [:]
        for (id, names) in epg.channelNames where epg.programmes[id] != nil {
            for n in names {
                let k = normalize(n)
                if !k.isEmpty && byName[k] == nil { byName[k] = id }
            }
        }
        var out: [String: String] = [:]
        for ch in channels {
            let id = ch.epgId.trimmed.lowercased()
            if !id.isEmpty && epg.programmes[id] != nil { out[ch.id] = id }
            else if let hit = byName[normalize(ch.name)] { out[ch.id] = hit }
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
