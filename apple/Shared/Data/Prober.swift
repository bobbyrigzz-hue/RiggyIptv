import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches something for a few seconds to see how fast it comes in. Nothing of it is kept.
final class Prober: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// `first`: how long it took until something came, in seconds. `bits`: how fast it came then, in bits a second.
    struct Told { var code = 0, first: Double?, bits: Double?, bytes = 0, notice = false }

    private let seconds: Double, most: Int, onSpeed: @Sendable (Double) -> Void
    private var began = 0.0, firstAt = 0.0, said = 0.0, kept = 0.0, told = Told(), all: [(at: Double, bytes: Int)] = [], done: ((Told) -> Void)?
    private var task: URLSessionDataTask?
    private init(_ seconds: Double, _ most: Int, _ onSpeed: @escaping @Sendable (Double) -> Void) { self.seconds = seconds; self.most = most; self.onSpeed = onSpeed }
    private static func clock() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    /// `most`: no more than so many bytes. `onSpeed` tells how fast it is a few times a second, on any thread.
    static func run(_ request: URLRequest, seconds: Double, most: Int, onSpeed: @escaping @Sendable (Double) -> Void = { _ in }) async -> Told {
        var r = request
        r.setValue("identity", forHTTPHeaderField: "Accept-Encoding"); r.timeoutInterval = 12; r.cachePolicy = .reloadIgnoringLocalCacheData
        let p = Prober(seconds, max(200_000, most), onSpeed), asked = r
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Told, Never>) in
                let q = OperationQueue(); q.maxConcurrentOperationCount = 1
                let conf = URLSessionConfiguration.ephemeral; conf.urlCache = nil; conf.timeoutIntervalForResource = seconds + 25
                let s = URLSession(configuration: conf, delegate: p, delegateQueue: q)
                q.addOperation {
                    p.done = { c.resume(returning: $0) }; p.began = clock()
                    let t = s.dataTask(with: asked); p.task = t
                    t.resume(); s.finishTasksAndInvalidate()
                    if p.dropped { t.cancel() }
                }
            }
        } onCancel: { p.dropped = true; p.task?.cancel() }
    }
    private var dropped = false

    private func over() {
        guard let d = done else { return }
        done = nil
        told.bits = Checkup.pace(all)
        d(told)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Fetcher.follows(request, after: task.originalRequest))
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let h = response as? HTTPURLResponse
        told.code = h?.statusCode ?? 200; told.first = Self.clock() - began
        let size = Pieces.read(h?.value(forHTTPHeaderField: "Content-Range"))?.size ?? response.expectedContentLength
        told.notice = Notice.isOne(size: size, known: 0, kind: (response.mimeType ?? "").lowercased(), ext: dataTask.originalRequest?.url?.pathExtension ?? "")
        if !(200...299).contains(told.code) || told.notice { completionHandler(.cancel); return over() }
        firstAt = Self.clock(); said = firstAt
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard done != nil else { return }
        told.bytes += data.count
        let now = Self.clock(), at = now - firstAt
        // (Some of them are enough, and the last.)
        if at - kept > 0.04 || all.isEmpty { all.append((at, told.bytes)); kept = at } else { all[all.count - 1] = (at, told.bytes) }
        if now - said > 0.15, let from = all.last(where: { $0.at <= at - 0.8 }) ?? all.first, at - from.at > 0.1 { said = now; onSpeed(Double(told.bytes - from.bytes) * 8 / (at - from.at)) }
        if at >= seconds || told.bytes >= most { dataTask.cancel(); over() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { over() }
}
