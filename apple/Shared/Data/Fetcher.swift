import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Glibc)
import Glibc
#endif

/// Fetches a large file with as many connections as are allowed, each of them putting what it gets in its place, and nothing in between.
///
/// It goes as fast as the line and the provider let it, but only while the app is running. What has come in is noted beside the file
/// again and again, so it goes on from there after a break, here or with iOS's own downloader (see Downloads.swift). A connection that's
/// cut or refused is asked for again; when one more is refused while others go on, it's left at those.
final class Fetcher: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum End: Equatable {
        /// It's all there.
        case whole
        /// The provider doesn't want to give it: what its server answered.
        case refused(Int)
        /// The connection was lost, again and again. `offline`: there's no internet at all.
        case lost(offline: Bool)
        /// So much more room would be needed.
        case noRoom(Int64)
        /// It isn't a film but a page with a few words, or it isn't there at all.
        case noVideo, gone
    }
    /// `waits`: the provider doesn't let it in at the moment.
    struct Now: Equatable { var bytes: Int64 = 0, size: Int64 = 0, speed = 0.0, lanes = 0, waits = false }

    /// One connection, and the part of the file that it brings.
    private final class Lane {
        let from: Int64, began: Double
        /// `at`: so far it has come, and that's noted up to `noted`. `to`: where it's let go, which can be before what it was asked for, `asked`.
        var at: Int64, noted: Int64, to: Int64, task: URLSessionDataTask?, answered = false, heard: Double, pace = Pace(), best = 0.0
        let asked: Int64
        init(_ s: Pieces.Span, clock: Double) { from = s.from; at = s.from; noted = s.from; to = s.to; asked = s.to; began = clock; heard = clock }
        var span: Pieces.Span { .init(from: at, to: to) }
    }

    private let request: URLRequest, file: URL, notes: URL
    private let queue = DispatchQueue(label: "riggy.fetcher", qos: .userInitiated), hands = OperationQueue()
    private let onChange: (Now) -> Void, onEnd: (End) -> Void

    // All of these only on `queue`.
    private var pieces: Pieces, lanes: [Lane] = [], timer: DispatchSourceTimer?, fd: Int32 = -1, over = false
    /// The server sends any part of it. Otherwise there's one connection, and it always begins at the beginning.
    private var anyPart = true
    private var allowed: Int
    /// The provider doesn't let in more than that, as it turned out.
    private var taken = Int.max
    /// Nothing is asked for before that. How often it was refused, was cut without bringing anything, or got an answer that doesn't fit,
    /// one after another.
    private var notBefore = 0.0, refusals = 0, cuts = 0, odd = 0
    /// When the last connection was let in, and how often one of the others was cut right after that.
    private var letIn = -100.0, pushed = 0
    private var pace = Pace(), slow = Slowdown(), savedAt = 0.0, toldAt = 0.0

    /// `file`: where it's put together, `notes`: where it's written down what of it is there. `most`: how many connections at a time.
    /// Both of the last are called on the main thread, and not any more after `stop`.
    init(_ request: URLRequest, file: URL, notes: URL, most: Int, onChange: @escaping (Now) -> Void, onEnd: @escaping (End) -> Void) {
        self.request = request; self.file = file; self.notes = notes; self.onChange = onChange; self.onEnd = onEnd
        allowed = max(1, most)
        pieces = Self.pieces(notes, of: file)
        super.init()
        hands.underlyingQueue = queue; hands.maxConcurrentOperationCount = 1
    }

    /// What's there of a file.
    static func pieces(_ notes: URL, of file: URL) -> Pieces {
        guard FileManager.default.fileExists(atPath: file.path), let d = try? Data(contentsOf: notes), let p = try? JSONDecoder().decode(Pieces.self, from: d) else { return Pieces() }
        return p
    }

    /// A part that was fetched some other way is put where it belongs, from its end on, so that it hardly takes more room than the film.
    /// (When the app is closed in the middle of that, the rest of the part is still there.)
    @discardableResult static func place(_ piece: URL, _ s: Pieces.Span, in file: URL, notes: URL) -> Bool {
        defer { try? FileManager.default.removeItem(at: piece) }
        let i = open(piece.path, O_RDWR), o = open(file.path, O_RDWR | O_CREAT, 0o644)
        defer { if i >= 0 { close(i) }; if o >= 0 { close(o) } }
        guard i >= 0, o >= 0 else { return false }
        var left = Int64(lseek(i, 0, SEEK_END)), room = [UInt8](repeating: 0, count: 4 << 20)
        guard left >= 0, left <= s.count else { return false }
        while left > 0 {
            let n = Int(min(left, Int64(room.count)))
            let ok = room.withUnsafeMutableBytes { r in
                var at = 0
                while at < n { let g = pread(i, r.baseAddress! + at, n - at, off_t(left) - off_t(n - at)); if g <= 0 { return false }; at += g }
                at = 0
                while at < n { let w = pwrite(o, r.baseAddress! + at, n - at, off_t(s.from + left) - off_t(n - at)); if w <= 0 { return false }; at += w }
                return true
            }
            guard ok, ftruncate(i, off_t(left - Int64(n))) == 0 else { return false }
            left -= Int64(n)
        }
        var p = pieces(notes, of: file)
        p.add(s)
        return (try? JSONEncoder().encode(p).write(to: notes, options: .atomic)) != nil
    }

    private static func clock() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    func start() {
        queue.async { [self] in
            guard !over else { return }
            fd = open(file.path, O_RDWR | O_CREAT, 0o644)
            guard fd >= 0 else { return end(.noRoom(0)) }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 0.5, repeating: 0.5); t.setEventHandler { [weak self] in self?.look() }
            timer = t; t.resume()
            fill()
        }
    }

    /// Lets go of every connection at once, and says what's there.
    @discardableResult func stop() -> Pieces {
        queue.sync { leave(); return pieces }
    }

    /// How many connections it may use from now on.
    var most: Int {
        get { queue.sync { allowed } }
        set {
            queue.async { [self] in
                allowed = max(1, newValue)
                while lanes.count > allowed, let l = lanes.min(by: { $0.at - $0.from < $1.at - $1.from }) { drop(l) }
                fill()
            }
        }
    }

    // MARK: connections

    /// Asks for as much at a time as is allowed. One after another: the next one only when the last has got an answer.
    private func fill() {
        let now = Self.clock()
        note()
        while !over, lanes.count < min(allowed, taken), now >= notBefore, !lanes.contains(where: { !$0.answered }) {
            if pieces.isWhole { return end(.whole) }
            // How large it is only the first answer says.
            guard pieces.size > 0, anyPart else {
                if lanes.isEmpty { ask(.init(from: 0, to: .max)) }
                return
            }
            let each = lanes.map { $0.pace.speed(over: 5, clock: now) }.max() ?? 0
            guard let n = pieces.next(busy: lanes.map(\.span), least: max(6_000_000, Int64(each * 4))) else { return }
            if let i = n.from { lanes[i].to = n.span.from }
            ask(n.span)
        }
        if !over, lanes.isEmpty, pieces.isWhole { end(.whole) }
    }

    private func ask(_ s: Pieces.Span) {
        let l = Lane(s, clock: Self.clock())
        var r = request
        // As it is: what's packed can't be fetched in parts.
        r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if anyPart { r.setValue("bytes=\(s.from)-" + (s.to < .max ? String(s.to - 1) : ""), forHTTPHeaderField: "Range") }
        let c = URLSessionConfiguration.default
        c.urlCache = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 25; c.timeoutIntervalForResource = 7 * 86_400
        // Each has a session of its own, or they could end up sharing a connection.
        let session = URLSession(configuration: c, delegate: self, delegateQueue: hands), t = session.dataTask(with: r)
        l.task = t; lanes.append(l)
        t.resume(); session.finishTasksAndInvalidate()
    }

    /// What has come in so far is there.
    private func note() { for l in lanes where l.at > l.noted { pieces.add(.init(from: l.noted, to: l.at)); l.noted = l.at } }
    /// This connection isn't wanted any more; what it brought is.
    private func drop(_ l: Lane) {
        note()
        lanes.removeAll { $0 === l }
        // It didn't bring anything: the one that it was to take something off goes on with that itself.
        if l.at == l.from, let d = lanes.first(where: { $0.to == l.from && $0.asked >= l.to }) { d.to = l.to }
        let t = l.task; l.task = nil
        t?.cancel()
    }
    private func lane(_ t: URLSessionTask) -> Lane? { lanes.first { $0.task === t } }

    private func leave() {
        guard !over else { return }
        over = true
        for l in lanes { drop(l) }
        timer?.cancel(); timer = nil
        if fd >= 0 { close(fd); fd = -1 }
        save()
    }
    private func end(_ e: End) {
        guard !over else { return }
        leave()
        DispatchQueue.main.async { [onEnd] in onEnd(e) }
    }

    private func save() {
        savedAt = Self.clock(); note()
        // Without parts it can't go on from there.
        if let d = try? JSONEncoder().encode(anyPart || pieces.isWhole ? pieces : Pieces()) { try? d.write(to: notes, options: .atomic) }
    }

    /// Twice a second: how fast it is, and whether every connection still brings something.
    private func look() {
        guard !over else { return }
        let now = Self.clock()
        for l in lanes {
            // Not a word for a long time.
            if now - l.heard > 22 { drop(l); cut(l); continue }
            guard l.answered, now - l.began > 3 else { continue }
            let speed = l.pace.speed(over: 6, clock: now)
            l.best = max(l.best, l.pace.speed(over: 4, clock: now))
            if anyPart, pieces.size > 0, slow.asksAgain(now: speed, just: l.pace.speed(over: 2, clock: now), best: l.best, age: now - l.began, brought: l.at - l.from, left: l.to - l.at, clock: now) {
                drop(l)
                // The provider has to notice first that this one is over.
                notBefore = max(notBefore, now + 0.8)
            }
        }
        if now - savedAt > 2 { save() }
        fill()
        guard !over else { return }
        let state = Now(bytes: pieces.bytes, size: pieces.size, speed: pace.speed(over: 5, clock: now), lanes: lanes.filter(\.answered).count, waits: refusals > 1 && !lanes.contains(where: \.answered))
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.queue.sync(execute: { self.over }) else { return }
            self.onChange(state)
        }
    }

    /// A connection was lost.
    private func cut(_ l: Lane, offline: Bool = false) {
        if !anyPart { pieces = Pieces(size: pieces.size) }
        cuts = l.at - l.from > 500_000 ? 0 : cuts + 1
        let now = Self.clock()
        // Whenever one more is let in another is cut: then with those that there are.
        if !lanes.isEmpty, now - letIn < 4 { pushed += 1; if pushed >= 2 { taken = lanes.count } }
        if lanes.isEmpty, offline || cuts > 7 { return end(.lost(offline: offline)) }
        notBefore = now + [0.5, 1, 2, 3, 5, 8, 12, 15][min(cuts, 7)]
    }

    /// One wasn't let in.
    private func refused(_ code: Int, end what: End? = nil) {
        refusals += 1
        // The provider may still count one that's over. If not, it's more than it wants to give: then with those that there are.
        if !lanes.isEmpty { if refusals > 2 { refusals = 0; taken = lanes.count } } else if refusals > 7 { return end(what ?? .refused(code)) }
        notBefore = Self.clock() + [1, 1, 2, 4, 7, 12, 20, 20][min(refusals, 7)]
    }

    // MARK: what the server says

    /// The address leads to another one, and that has to know as well what's wanted.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.follows(request, after: task.originalRequest))
    }
    static func follows(_ request: URLRequest, after first: URLRequest?) -> URLRequest {
        var r = request
        for h in ["Range", "Accept-Encoding", "User-Agent", "Referer"] { if let v = first?.value(forHTTPHeaderField: h) { r.setValue(v, forHTTPHeaderField: h) } }
        return r
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard !over, let l = lane(dataTask) else { return completionHandler(.cancel) }
        let h = response as? HTTPURLResponse, code = h?.statusCode ?? 200, length = response.expectedContentLength, kind = response.mimeType ?? ""
        func no() { completionHandler(.cancel); drop(l) }
        switch code {
        case 200...299 where length < 0 && (kind.hasPrefix("text/html") || kind.hasSuffix("json")) || code != 206 && isNotice(length, kind):
            // Not the film but a few words or pictures, and mostly they say that it's one connection too many.
            no()
            return refused(403, end: pieces.bytes == 0 ? .noVideo : nil)
        case 206:
            let part = Pieces.read(h?.value(forHTTPHeaderField: "Content-Range"))
            if let part, isNotice(part.size, kind) { no(); return refused(403, end: pieces.bytes == 0 ? .noVideo : nil) }
            guard let r = part, r.from == l.at, pieces.size == 0 || r.size == pieces.size else { no(); return differs() }
            if pieces.size == 0 { guard knows(r.size, l) else { return completionHandler(.cancel) } }
        case 200...299:
            // All of it, whatever was asked for: that's of use only at the beginning.
            if anyPart, l.at > 0 || lanes.count > 1 || pieces.bytes > 0 { no(); return differs(inParts: false) }
            anyPart = false
            if length > 0 { guard knows(length, l) else { return completionHandler(.cancel) } }
        case 404, 410:
            no()
            if lanes.isEmpty { end(.gone) }
            return
        case 416:
            // There isn't so much of it: it's something else, or the film isn't the same any more.
            no()
            let size = h?.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int64($0) } ?? -1
            return isNotice(size, kind) ? refused(403) : differs()
        case 401, 403, 407, 408, 425, 429, 500...: no(); return refused(code)
        default:
            no()
            if lanes.isEmpty { end(.refused(code)) }
            return
        }
        l.answered = true; l.heard = Self.clock(); letIn = l.heard; refusals = 0; odd = 0
        completionHandler(.allow)
        fill()
    }

    private func isNotice(_ size: Int64, _ kind: String) -> Bool { Notice.isOne(size: size, known: pieces.size, kind: kind.lowercased(), ext: request.url?.pathExtension ?? "") }

    /// It's so large. False if there's no room for it.
    private func knows(_ size: Int64, _ l: Lane) -> Bool {
        if let free = Self.room(for: file), free < size + 150_000_000 { end(.noRoom(size + 150_000_000 - free)); return false }
        pieces.size = size
        l.to = min(l.to, size)
        guard ftruncate(fd, off_t(size)) == 0 else { end(.noRoom(size)); return false }
        return true
    }
    private static func room(for file: URL) -> Int64? {
        #if canImport(Darwin)
        return (try? file.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? $0 : nil }
        #else
        return nil
        #endif
    }

    /// The answer doesn't fit to what's there: it's another film than before, or it doesn't come in parts. If that's what it says again,
    /// everything is fetched from the beginning.
    private func differs(inParts: Bool = true) {
        odd += 1
        notBefore = Self.clock() + 1.5
        guard odd >= 3 else { return }
        for l in lanes { drop(l) }
        odd = 0; pieces = Pieces(); anyPart = inParts && anyPart
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !over, let l = lane(dataTask) else { return }
        let n = Int(min(Int64(data.count), l.to - l.at)), now = Self.clock()
        let ok = data.withUnsafeBytes { raw -> Bool in
            var at = 0
            while at < n {
                let w = pwrite(fd, raw.baseAddress! + at, n - at, off_t(l.at) + off_t(at))
                if w <= 0 { if w < 0, errno == EINTR { continue }; return false }
                at += w
            }
            return true
        }
        guard ok else { return end(.noRoom(max(0, pieces.size - pieces.bytes))) }
        l.at += Int64(n); l.heard = now
        l.pace.came(Int64(n), clock: now); pace.came(Int64(n), clock: now)
        if l.at - l.from > 500_000 { cuts = 0 }
        if l.at >= l.to { drop(l); fill() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !over, let l = lane(task) else { return }
        l.task = nil; drop(l)
        if error == nil, l.answered, pieces.size == 0 {
            // It didn't say how large it is; this is all.
            pieces.size = l.at
            _ = ftruncate(fd, off_t(l.at))
            return end(l.at < Notice.least ? .noVideo : .whole)
        }
        let code = (error as? URLError)?.code
        cut(l, offline: code == .notConnectedToInternet || code == .dataNotAllowed || code == .internationalRoamingOff)
    }
}
