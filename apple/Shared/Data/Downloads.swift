import Foundation
import Network

/// A movie or episode saved on the device for watching without internet.
struct DownloadRecord: Codable, Identifiable, Equatable {
    var ref: MediaRef
    var title: String
    var subtitle: String = ""
    var image: String = ""
    var parentId: String = ""
    /// File name inside the downloads folder. Empty until the download has finished.
    var fileName: String = ""
    var bytes: Int64 = 0
    var addedAt: Int = 0
    /// Set when the last attempt failed; cleared when it is retried.
    var failure: String = ""
    /// Waiting for its turn (one download at a time), or for the player to finish.
    var queued: Bool? = nil
    /// True when the connection dropped part-way and the download will carry on from where it stopped.
    var waitingForNetwork: Bool? = nil

    var id: String { ref.key }
    var isDone: Bool { !fileName.isEmpty }
    var isQueued: Bool { queued == true && !isDone }

    var playItem: PlayItem { PlayItem(ref: ref, title: title, subtitle: subtitle, image: image, parentId: parentId) }
}

/// Downloads movie and episode files with a background URL session, so they keep going when the app
/// is closed. Files live in Application Support (not backed up to iCloud) and play with no network.
/// Used only from the main thread: the session delivers its callbacks on the main queue.
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var records: [DownloadRecord] = []
    /// Progress of running downloads, 0...1, or -1 while the size is unknown.
    @Published private(set) var progress: [String: Double] = [:]

    /// Handed over by the app delegate when iOS wakes the app for finished background downloads.
    var backgroundCompletion: (() -> Void)?

    private static let sessionId = "com.riggyiptv.app.downloads"
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var session: URLSession!
    /// Used when the phone's background downloader won't take a file (some provider servers upset it).
    /// These keep going while the app is open, and carry on when it's opened again.
    private lazy var direct = URLSession(configuration: .default, delegate: self, delegateQueue: OperationQueue.main)
    private var useDirect = Set<String>()
    /// What went wrong last, for the self test.
    private(set) var lastFailure = ""
    private let network = NWPathMonitor()
    /// True while something is playing from a provider that only allows one connection.
    private var holders = Set<ObjectIdentifier>()
    private var held: Bool { !holders.isEmpty }
    /// False until downloads that kept running while the app was closed are found again.
    private var ready = false
    private var retries: [String: Int] = [:]
    private var online = true

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = base.appendingPathComponent("Downloads", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
        return dir
    }

    private static var indexFile: URL { folder.appendingPathComponent("downloads.json") }

    private override init() {
        super.init()
        if let data = try? Data(contentsOf: Self.indexFile),
           let saved = try? JSONDecoder().decode([DownloadRecord].self, from: data) {
            // Drop finished records whose file has gone missing.
            records = saved.filter { !$0.isDone || FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent($0.fileName).path) }
        }
        let cfg = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
        cfg.isDiscretionary = false
        cfg.sessionSendsLaunchEvents = true
        cfg.allowsCellularAccess = true
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: OperationQueue.main)
        // When the internet comes back, carry on with downloads that stopped part-way.
        network.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                let nowOnline = path.status == .satisfied
                if nowOnline && !self.online { self.resumeWaiting() }
                self.online = nowOnline
            }
        }
        network.start(queue: DispatchQueue(label: "riggy.downloads.network"))
        // Reattach to downloads that kept running while the app was closed.
        session.getAllTasks { [weak self] all in
            DispatchQueue.main.async {
                guard let self else { return }
                for case let t as URLSessionDownloadTask in all {
                    if let key = t.taskDescription, self.records.contains(where: { $0.id == key }) {
                        self.tasks[key] = t
                        self.progress[key] = -1
                    } else {
                        t.cancel()
                    }
                }
                // Unfinished records with no task were interrupted. Ones with saved progress carry on now;
                // the rest are shown as stopped so they can be retried.
                for i in self.records.indices where !self.records[i].isDone && !self.records[i].isQueued && self.tasks[self.records[i].id] == nil {
                    let key = self.records[i].id
                    if self.resumeData(key) != nil {
                        self.records[i].waitingForNetwork = true
                        if self.records[i].failure.isEmpty { self.records[i].failure = "Paused. It will carry on when you're online." }
                    } else if self.records[i].failure.isEmpty {
                        self.records[i].failure = "Download stopped. Tap to try again."
                    }
                }
                self.save()
                self.ready = true
                self.resumeWaiting()
            }
        }
    }

    // MARK: queries

    func record(_ ref: MediaRef) -> DownloadRecord? { records.first { $0.id == ref.key } }

    /// The saved file for an item, if it has finished downloading.
    func localURL(_ ref: MediaRef) -> URL? {
        guard let r = record(ref), r.isDone else { return nil }
        let url = Self.folder.appendingPathComponent(r.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func isRunning(_ ref: MediaRef) -> Bool { tasks[ref.key] != nil }

    var totalBytes: Int64 { records.filter(\.isDone).reduce(0) { $0 + $1.bytes } }

    // MARK: actions

    /// Starts downloading `item` from the first address that is a plain file (live streams and HLS can't be saved).
    func start(_ item: PlayItem, urls: [String]) throws {
        guard item.ref.kind == .movie || item.ref.kind == .episode else {
            throw UserFacingError("Only movies and episodes can be downloaded.")
        }
        guard let address = urls.first(where: { !Self.isStreamingOnly($0) }), let url = URL(string: address),
              url.scheme?.lowercased().hasPrefix("http") == true else {
            throw UserFacingError("This video is only available as a stream, so it can't be downloaded.")
        }
        if tasks[item.ref.key] != nil { return }
        var rec = record(item.ref) ?? DownloadRecord(ref: item.ref, title: item.title, subtitle: item.subtitle,
                                                     image: item.image, parentId: item.parentId, addedAt: nowMs())
        rec.failure = ""
        rec.fileName = ""
        rec.waitingForNetwork = nil
        rec.queued = true
        addresses[rec.id] = url
        pendingExt[rec.id] = Self.fileExtension(url, fallback: item.ref.ext)
        retries[rec.id] = 0
        // New ones go to the end of the queue; the list shows the newest first.
        records = [rec] + records.filter { $0.id != rec.id }
        save()
        startNext()
    }

    /// Where each waiting file is. Kept in memory only, because addresses contain the provider login.
    private var addresses: [String: URL] = [:]
    /// Asks the app for a waiting file's address again after a restart.
    var addressFor: ((MediaRef) -> URL?)?

    private var oldestQueued: DownloadRecord? { records.last { $0.isQueued && tasks[$0.id] == nil } }

    /// Starts the next waiting download, if nothing else is using the connection.
    func startNext() {
        guard ready, !held, tasks.isEmpty, let rec = oldestQueued else { return }
        guard let url = addresses[rec.id] ?? addressFor?(rec.ref) else {
            // The playlists may still be loading; tried again when they're ready.
            return
        }
        if pendingExt[rec.id] == nil { pendingExt[rec.id] = Self.fileExtension(url, fallback: rec.ref.ext) }
        var request = URLRequest(url: url)
        request.setValue(rec.ref.userAgent.ifBlank(Http.userAgent), forHTTPHeaderField: "User-Agent")
        if !rec.ref.referrer.isBlank { request.setValue(rec.ref.referrer, forHTTPHeaderField: "Referer") }
        // Carry on from where it stopped if part of it is already saved.
        let via: URLSession = useDirect.contains(rec.id) ? direct : session
        let task: URLSessionDownloadTask
        if let data = resumeData(rec.id) {
            task = via.downloadTask(withResumeData: data)
            clearResumeData(rec.id)
        } else {
            task = via.downloadTask(with: request)
        }
        // The task carries the record key so it can be matched again after the app restarts.
        task.taskDescription = rec.id
        tasks[rec.id] = task
        progress[rec.id] = -1
        if let i = records.firstIndex(where: { $0.id == rec.id }) {
            records[i].queued = nil
            records[i].waitingForNetwork = nil
            records[i].failure = ""
        }
        save()
        task.resume()
    }

    /// Downloads wait while something plays from the same one-connection provider, then carry on.
    func hold(_ on: Bool, by player: AnyObject) {
        let was = held
        if on { holders.insert(ObjectIdentifier(player)) } else { holders.remove(ObjectIdentifier(player)) }
        guard held != was else { return }
        if held {
            for (key, task) in tasks {
                tasks[key] = nil
                progress[key] = nil
                if let i = records.firstIndex(where: { $0.id == key }) { records[i].queued = true }
                task.cancel(byProducingResumeData: { [weak self] data in
                    guard let data else { return }
                    DispatchQueue.main.async {
                        guard let self, self.record(key: key)?.isQueued == true, self.tasks[key] == nil else { return }
                        self.saveResumeData(data, key: key)
                    }
                })
            }
            save()
        } else {
            // Give the player's connection a moment to close.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startNext() }
        }
    }

    var isHeld: Bool { held }
    private func record(key: String) -> DownloadRecord? { records.first { $0.id == key } }

    func cancel(_ ref: MediaRef) {
        clearResumeData(ref.key)
        tasks[ref.key]?.cancel()
        tasks[ref.key] = nil
        progress[ref.key] = nil
        records.removeAll { $0.id == ref.key && !$0.isDone }
        save()
        startNext()
    }

    func delete(_ ref: MediaRef) {
        clearResumeData(ref.key)
        tasks[ref.key]?.cancel()
        tasks[ref.key] = nil
        progress[ref.key] = nil
        if let r = record(ref), r.isDone {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(r.fileName))
        }
        records.removeAll { $0.id == ref.key }
        save()
        startNext()
    }

    func deleteAll() {
        for r in records { delete(r.ref) }
    }

    // MARK: resuming

    private func resumeFile(_ key: String) -> URL { Self.folder.appendingPathComponent(stableId(key) + ".resume") }
    fileprivate func resumeData(_ key: String) -> Data? { try? Data(contentsOf: resumeFile(key)) }
    fileprivate func saveResumeData(_ data: Data, key: String) { try? data.write(to: resumeFile(key), options: .atomic) }
    private func clearResumeData(_ key: String) { try? FileManager.default.removeItem(at: resumeFile(key)) }

    /// Puts every download that was waiting for the internet back in the queue, from where it stopped.
    func resumeWaiting() {
        for i in records.indices where records[i].waitingForNetwork == true && tasks[records[i].id] == nil {
            records[i].waitingForNetwork = nil
            records[i].failure = ""
            records[i].queued = true
        }
        save()
        startNext()
    }

    /// The connection dropped: keep what has been downloaded so far and wait for the internet.
    fileprivate func interrupted(key: String, resume: Data?) {
        if let resume { saveResumeData(resume, key: key) }
        tasks[key] = nil
        progress[key] = nil
        if let i = records.firstIndex(where: { $0.id == key }) {
            records[i].waitingForNetwork = true
            records[i].failure = online ? "Trying again in a moment…" : "Paused. It will carry on when you're online."
        }
        save()
        // If the internet is still there (a brief drop), carry on in a moment.
        if online { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.resumeWaiting() } }
    }

    /// Whether a failed download is worth another go by itself (up to 6 in a row).
    fileprivate func tryAgain(_ key: String) -> Bool {
        let n = (retries[key] ?? 0) + 1
        retries[key] = n
        return n <= 6
    }

    // MARK: helpers

    private var pendingExt: [String: String] = [:]

    private func save() {
        if let data = try? JSONEncoder().encode(records) { try? data.write(to: Self.indexFile, options: .atomic) }
    }

    static func isStreamingOnly(_ address: String) -> Bool {
        let lower = address.lowercased()
        return lower.contains(".m3u8") || lower.contains(".m3u?") || lower.hasSuffix(".m3u") || lower.contains("timeshift.php")
    }

    static func fileExtension(_ url: URL, fallback: String) -> String {
        let e = url.pathExtension.lowercased()
        if ["mp4", "m4v", "mov", "mkv", "avi", "ts", "webm", "flv", "wmv", "mpg", "mpeg"].contains(e) { return e }
        let f = fallback.lowercased()
        return f.isEmpty ? "mp4" : f
    }

    static func safeName(_ key: String, ext: String) -> String {
        "\(stableId(key)).\(ext)"
    }

    fileprivate func finished(key: String, fileName: String, bytes: Int64) {
        tasks[key] = nil
        progress[key] = nil
        pendingExt[key] = nil
        if let i = records.firstIndex(where: { $0.id == key }) {
            records[i].fileName = fileName
            records[i].bytes = bytes
            records[i].failure = ""
            records[i].queued = nil
        }
        retries[key] = nil
        addresses[key] = nil
        save()
        startNext()
    }

    fileprivate func failed(key: String, message: String) {
        tasks[key] = nil
        progress[key] = nil
        pendingExt[key] = nil
        if let i = records.firstIndex(where: { $0.id == key }) {
            records[i].failure = message
            records[i].queued = nil
        }
        save()
        startNext()
    }

    fileprivate func updateProgress(key: String, written: Int64, expected: Int64) {
        if written > 5_000_000 { retries[key] = 0 }
        progress[key] = expected > 0 ? min(1, Double(written) / Double(expected)) : -1
    }

    fileprivate func extensionFor(key: String, url: URL?) -> String {
        if let e = pendingExt[key] { return e }
        let fallback = records.first { $0.id == key }?.ref.ext ?? ""
        return url.map { Self.fileExtension($0, fallback: fallback) } ?? (fallback.isEmpty ? "mp4" : fallback)
    }
}

// The session delivers its callbacks on the main queue (see init).
extension DownloadManager: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let requestURL = downloadTask.originalRequest?.url
        // The temporary file is deleted when this method returns, so move it now.
        let ext = extensionFor(key: key, url: requestURL)
        let name = DownloadManager.safeName(key, ext: ext)
        let dest = DownloadManager.folder.appendingPathComponent(name)
        var bytes: Int64 = 0
        var moveError: String?
        if status >= 400 {
            moveError = status == 401 || status == 403
                ? "Your provider refused the download (\(status)). Your subscription may not allow downloads."
                : "Your provider's server answered \(status). Try again later."
        } else {
            do {
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: location, to: dest)
                bytes = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? 0
                if bytes < 100_000 {
                    // A tiny "video" is almost always an error page from the provider.
                    try? FileManager.default.removeItem(at: dest)
                    moveError = "The download didn't contain a video. Try again later."
                }
            } catch {
                moveError = "The video couldn't be saved. Check there's enough free space."
            }
        }
        if [401, 403, 429, 500, 502, 503, 509].contains(status), tryAgain(key) {
            // The account is still busy with the last stream: not a real refusal, so try again shortly.
            interrupted(key: key, resume: nil)
        } else if let moveError { failed(key: key, message: moveError) }
        else { finished(key: key, fileName: name, bytes: bytes) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = downloadTask.taskDescription else { return }
        updateProgress(key: key, written: totalBytesWritten, expected: totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let key = task.taskDescription else { return }
        // Stopped on purpose (cancelled, or waiting while something plays).
        guard tasks[key] === task else { return }
        let ns = error as NSError
        // Progress so far, if the server allows carrying on later.
        if let data = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, records.contains(where: { $0.id == key }) {
            interrupted(key: key, resume: data)
            return
        }
        let cancelled = ns.code == NSURLErrorCancelled
        if cancelled { return }
        lastFailure = "\(ns.domain) \(ns.code) \(ns.userInfo[NSUnderlyingErrorKey] ?? "")"
        // Not a network problem: the background downloader itself gave up, so do this one directly.
        if ![NSURLErrorNotConnectedToInternet, NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost].contains(ns.code) { useDirect.insert(key) }
        if tryAgain(key) { interrupted(key: key, resume: nil); return }
        failed(key: key, message: "The download stopped: \((Http.friendly(error) as? UserFacingError)?.message ?? "The connection was lost.") Tap to try again.")
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        backgroundCompletion?()
        backgroundCompletion = nil
    }
}
