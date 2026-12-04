#if os(iOS)
import Foundation

/// The RiggyIPTV engine's network reader (FFmpeg reads the stream through it).
///
/// Why not FFmpeg's own: IPTV accounts usually allow one connection at a time, and FFmpeg opens
/// its next connection (on a seek, or a reconnect) before closing the previous one, so the provider
/// answers "401 Unauthorized". This reader always closes the old request, waits for it to finish,
/// and only then opens the next, always from the original address (redirect tokens are often
/// single-use), with the same headers each time.
final class HTTPSource: NSObject, URLSessionDataDelegate {
    enum Failure: Error { case http(Int), network(String), aborted }

    let url: URL
    let headers: [String: String]
    let live: Bool

    private var session: URLSession!
    private let cond = NSCondition()
    private var buffer = Data()
    private var readPos = 0
    private var task: URLSessionDataTask?
    private var taskDone = true
    private var finished = false
    private var failure: Failure?
    private var gotResponse = false
    private var suspended = false
    private var aborted = false

    /// Where the current request started in the file, and how far we've read.
    private(set) var position: Int64 = 0
    /// Total size, when the server says (films).
    private(set) var length: Int64 = -1
    /// The server answers byte-range requests, so seeking works.
    private(set) var rangesWork = false
    private(set) var lastError = ""

    private let maxBuffered = 8 * 1024 * 1024

    init(url: URL, headers: [String: String], live: Bool) {
        self.url = url
        self.headers = headers
        self.live = live
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 0
        c.httpMaximumConnectionsPerHost = 1
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.httpShouldUsePipelining = false
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        session = URLSession(configuration: c, delegate: self, delegateQueue: q)
    }

    deinit {
        if suspended { task?.resume() }
        task?.cancel()
        session.invalidateAndCancel()
    }

    // MARK: requests

    /// Starts reading at `offset`, after the previous request has fully closed.
    /// Returns nil, or why the server refused.
    @discardableResult
    func start(at offset: Int64) -> Failure? {
        closeCurrent()
        cond.lock()
        if aborted { cond.unlock(); return .aborted }
        buffer.removeAll(keepingCapacity: true)
        readPos = 0
        finished = false
        failure = nil
        gotResponse = false
        suspended = false
        position = offset
        taskDone = false
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if !live { req.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        req.setValue("close", forHTTPHeaderField: "Connection")
        let t = session.dataTask(with: req)
        task = t
        cond.unlock()
        t.resume()

        // Wait for the server's answer, so a refusal is reported straight away.
        cond.lock()
        defer { cond.unlock() }
        while !gotResponse && !finished && !aborted { cond.wait(until: Date().addingTimeInterval(0.1)) }
        if aborted { return .aborted }
        if let f = failure, !gotResponse || buffer.isEmpty { return f }
        return nil
    }

    /// Cancels the current request and waits (up to 2 s) until the connection is really closed.
    private func closeCurrent() {
        cond.lock()
        let t = task
        let wasSuspended = suspended
        task = nil
        suspended = false
        cond.unlock()
        guard let t else { return }
        // A paused download keeps its connection open, and cancelling it may not close it until it
        // runs again; the provider would then see the account as still busy. Resume, then cancel.
        if wasSuspended { t.resume() }
        t.cancel()
        cond.lock()
        let until = Date().addingTimeInterval(2)
        while !taskDone && Date() < until { cond.wait(until: Date().addingTimeInterval(0.05)) }
        cond.unlock()
    }

    func abort() {
        cond.lock()
        aborted = true
        cond.broadcast()
        let t = task
        let wasSuspended = suspended
        suspended = false
        cond.unlock()
        if wasSuspended { t?.resume() }
        t?.cancel()
    }

    func close() {
        closeCurrent()
        session.invalidateAndCancel()
    }

    // MARK: reading (FFmpeg's thread)

    /// Copies up to `size` bytes. Returns 0 at the end, -1 on error or abort.
    func read(into dst: UnsafeMutablePointer<UInt8>, size: Int) -> Int {
        cond.lock()
        defer { cond.unlock() }
        while buffer.count - readPos == 0 && !finished && !aborted {
            if suspended { task?.resume(); suspended = false }
            cond.wait(until: Date().addingTimeInterval(0.1))
        }
        if aborted { return -1 }
        let available = buffer.count - readPos
        if available == 0 {
            if let f = failure { lastError = describe(f); return -1 }
            return 0
        }
        let n = min(size, available)
        buffer.withUnsafeBytes { raw in
            dst.update(from: raw.baseAddress!.advanced(by: readPos).assumingMemoryBound(to: UInt8.self), count: n)
        }
        readPos += n
        position += Int64(n)
        // Drop what's been read now and then, and let the download continue if it was paused.
        if readPos > 1_048_576 {
            buffer.removeSubrange(0..<readPos)
            readPos = 0
        }
        if suspended && buffer.count - readPos < maxBuffered / 2 {
            task?.resume()
            suspended = false
        }
        return n
    }

    func describe(_ f: Failure) -> String {
        switch f {
        case .http(let code): return "Server returned \(code) \(HTTPURLResponse.localizedString(forStatusCode: code))"
        case .network(let m): return m
        case .aborted: return "Stopped"
        }
    }

    // MARK: URLSession delegate (its own queue)

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        cond.lock()
        defer { cond.broadcast(); cond.unlock() }
        guard dataTask === task else { completionHandler(.cancel); return }
        gotResponse = true
        let code = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(code) else {
            failure = .http(code)
            lastError = describe(.http(code))
            finished = true
            completionHandler(.cancel)
            return
        }
        if let h = response as? HTTPURLResponse {
            if code == 206 {
                rangesWork = true
                if let cr = h.value(forHTTPHeaderField: "Content-Range"), let total = cr.split(separator: "/").last.flatMap({ Int64($0) }) {
                    length = total
                }
            } else {
                // A full answer to a ranged request starts from byte 0.
                if position != 0 { position = 0 }
                if h.expectedContentLength > 0 { length = h.expectedContentLength }
                if h.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() == "bytes" { rangesWork = true }
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        cond.lock()
        defer { cond.broadcast(); cond.unlock() }
        guard dataTask === task else { return }
        buffer.append(data)
        if buffer.count - readPos > maxBuffered && !suspended {
            dataTask.suspend()
            suspended = true
        }
    }

    func urlSession(_ session: URLSession, task t: URLSessionTask, didCompleteWithError error: Error?) {
        cond.lock()
        defer { cond.broadcast(); cond.unlock() }
        // Any finished request means its connection is gone.
        if t === task || task == nil { taskDone = true }
        guard t === task else { taskDone = true; return }
        finished = true
        if let e = error as? URLError, e.code != .cancelled, failure == nil {
            failure = .network(e.localizedDescription)
            lastError = e.localizedDescription
        }
    }
}
#endif
