import Foundation

/// Asks a server how big a film is. Only its first byte is asked for, and the answer's head says of how many.
final class Weigher: NSObject, URLSessionDataDelegate {
    private var done: ((Int64) -> Void)?

    /// In bytes, 0 if there's no telling.
    static func ask(_ request: URLRequest) async -> Int64 {
        var r = request
        r.setValue("bytes=0-0", forHTTPHeaderField: "Range"); r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        r.timeoutInterval = 12
        return await withCheckedContinuation { (c: CheckedContinuation<Int64, Never>) in
            let w = Weigher()
            w.done = { c.resume(returning: $0) }
            let q = OperationQueue(); q.maxConcurrentOperationCount = 1
            let s = URLSession(configuration: .ephemeral, delegate: w, delegateQueue: q)
            s.dataTask(with: r).resume()
            s.finishTasksAndInvalidate()
        }
    }

    private func say(_ n: Int64) { done?(n); done = nil }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Fetcher.follows(request, after: task.originalRequest))
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let h = response as? HTTPURLResponse, kind = (response.mimeType ?? "").lowercased()
        let n = h?.statusCode == 206 ? Pieces.read(h?.value(forHTTPHeaderField: "Content-Range"))?.size ?? 0 : h?.statusCode == 200 ? response.expectedContentLength : 0
        // A few words, or a short clip that says there's no connection free, is no film.
        say(n > 0 && !Notice.isOne(size: n, known: 0, kind: kind, ext: dataTask.originalRequest?.url?.pathExtension ?? "") ? n : 0)
        completionHandler(.cancel)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { say(0) }
}
