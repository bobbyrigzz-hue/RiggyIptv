import Foundation
import Network
#if os(iOS)
import UIKit
import UserNotifications
#endif

extension DownloadRecord {
    /// For the player, and for asking for it again.
    var playItem: PlayItem { PlayItem(ref: ref, title: title, subtitle: subtitle, image: image, parentId: parentId, poster: poster ?? "") }
}

/// Saves movies and episodes on the phone. Files live in Application Support (not backed up to iCloud) and play with no network.
///
/// While the app is open it fetches them itself, with as many connections as the subscription has to spare (see Fetcher). When it's left,
/// iOS's own downloader fetches what's still missing of that one, also when the app is closed. The next ones the app fetches itself again
/// where iOS lets it go on (see Continued); otherwise iOS gets them too, but it takes its time with what's only asked for then.
/// When the app comes back it takes over again. Used only from the main thread: the sessions deliver their callbacks on the main queue.
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var records: [DownloadRecord] = []
    /// Progress of running downloads, 0...1, or -1 while the size is unknown.
    @Published private(set) var progress: [String: Double] = [:]
    /// How fast the one that's running comes in, in bytes a second, and how much of it is still to come.
    struct Haste: Equatable { var speed = 0.0, left: Int64 = 0, lanes = 1, waits = false }
    @Published private(set) var haste: [String: Haste] = [:]

    /// Handed over by the app delegate when iOS wakes the app for finished background downloads.
    var backgroundCompletion: (() -> Void)? { didSet { if backgroundCompletion != nil { wokenFor() } } }

    private static let sessionId = "com.riggyiptv.app.downloads"
    /// Those that iOS's downloader is at: one for the whole of a film, or one for each part that's missing.
    private var tasks: [String: [URLSessionDownloadTask]] = [:]
    private var session: URLSession!
    /// The one that the app is fetching itself.
    private var own: (key: String, fetcher: Fetcher)?
    /// Asks the provider how many connections there are, and how many of them are in use.
    var connections: ((MediaRef) async -> (allowed: Int, used: Int)?)?
    /// How many connections the user wants for it; 0 leaves it to the app.
    var wished = 0 { didSet { if wished != oldValue { asks(after: 0) } } }
    private var asker: Task<Void, Never>?
    /// The app isn't on the screen, or is about to leave it.
    private var away = false
    /// What was finished since then.
    private var finishedAway: [DownloadRecord] = []
    /// It isn't, and still it goes on.
    private var staysOn: Bool {
        #if os(iOS)
        return Continued.shared.isOn
        #else
        return false
        #endif
    }
    /// What has come in of each since the last time that everything was done.
    private var came: [String: (first: Int64, last: Int64, size: Int64)] = [:]
    /// How fast the app was when it fetched one itself.
    private var ownSpeed = 0.0
    /// What iOS had brought when the app came back, and when that was.
    private var cameBack: (clock: Date, bytes: Int64)?
    /// How fast iOS's downloader is, and what it had brought when it was last looked at.
    private var pace = (key: "", bytes: Int64(0), last: Date.distantPast, of: Pace())
    /// For putting parts in their place, which can take a few seconds.
    private let disk = DispatchQueue(label: "riggy.downloads.disk", qos: .userInitiated)
    private var placing = 0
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
    /// Something plays from the internet: that comes first, so there's only one connection for downloads.
    private var watching = Set<ObjectIdentifier>()
    /// False until downloads that kept running while the app was closed are found again, and until then: those of iOS's that said they're over.
    private var ready = false
    private var heard = Set<Int>()
    private var retries: [String: Int] = [:]
    /// How often a download got no connection, one time after another.
    private var refusals: [String: Int] = [:]
    /// There's internet, and of a kind that may be used for this.
    private var online = true
    /// There is, but it's mobile data, and that may not be used.
    private var onlyMobile = false
    /// There's none at all: downloads are what can be watched.
    @Published private(set) var noInternet = false
    /// Whether mobile data may be used, or only Wi-Fi.
    var onMobile = true { didSet { if onMobile != oldValue { looks(at: network.currentPath) } } }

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
        readRecords()
        let cfg = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
        cfg.isDiscretionary = false
        // Otherwise it makes way for everything else on the line, and brings only a tenth of what it could (see `give`).
        cfg.networkServiceType = .responsiveData
        cfg.sessionSendsLaunchEvents = true
        cfg.allowsCellularAccess = true
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: OperationQueue.main)
        // When the internet comes back, carry on with downloads that stopped part-way.
        network.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.looks(at: path) }
        }
        network.start(queue: DispatchQueue(label: "riggy.downloads.network"))
        attach()
        #if os(iOS)
        away = UIApplication.shared.applicationState == .background
        // Before it's in the background: what's asked for then iOS only does when it suits it.
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.leaves() }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.comesBack() }
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in self?.unlocked() }
        // Then iOS is to go on with it, now or when it suits it.
        Continued.shared.onEnd = { [weak self] in
            guard let self, self.away else { return }
            self.handsOver(); self.resumeWaiting()
        }
        #endif
    }

    /// The list is there and can't be read: iOS started the app after a restart, before the phone was unlocked for the first time. Nothing
    /// is written then and nothing is cleared away until it can be.
    private var unread = false
    private func readRecords() {
        let data = try? Data(contentsOf: Self.indexFile)
        unread = data == nil && FileManager.default.fileExists(atPath: Self.indexFile.path)
        guard let data, let saved = try? JSONDecoder().decode([DownloadRecord].self, from: data) else { return }
        // Drop finished records whose file has gone missing.
        records = saved.filter { !$0.isDone || FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent($0.fileName).path) }
    }
    private func unlocked() {
        guard unread else { return }
        readRecords()
        if !unread { Self.trace("the list can be read now"); attach() }
    }

    /// Reattach to downloads that kept running while the app was closed.
    private func attach() {
        guard !unread else { return Self.trace("the list can't be read yet") }
        session.getAllTasks { [weak self] all in
            DispatchQueue.main.async {
                guard let self else { return }
                Self.trace("iOS has \(all.count): " + all.map { "\(Self.what($0)) state \($0.state.rawValue) \($0.countOfBytesReceived / 1_000_000) MB" }.joined(separator: ", "))
                for case let t as URLSessionDownloadTask in all where !self.heard.contains(t.taskIdentifier) {
                    if let key = Self.part(t).key, let i = self.records.firstIndex(where: { $0.id == key && !$0.isDone }) {
                        self.tasks[key, default: []].append(t)
                        self.progress[key] = -1
                        self.records[i].queued = nil
                    } else {
                        Self.stop(t)
                    }
                }
                self.placeLeftovers()
                // Those that were finished while the app was closed say so in the next moment, before or after this. And it's only known then
                // whether somebody opened the app, or iOS did in the background.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.begins() }
            }
        }
    }

    /// Everything that went on while the app was closed is known by now.
    private func begins() {
        for (key, all) in tasks {
            // (Nothing more comes of one that's over.)
            let left = all.filter { $0.state != .completed }
            tasks[key] = left.isEmpty ? nil : left
            if left.isEmpty { progress[key] = nil }
        }
        // Unfinished ones with no task were interrupted, and carry on now. Those that failed can be tried again by hand.
        for i in records.indices where !records[i].isDone && !records[i].isQueued && !isRunning(records[i].id) {
            guard records[i].failure.isEmpty || resumeData(records[i].id) != nil else { continue }
            records[i].waitingForNetwork = true
            if records[i].failure.isEmpty { records[i].failure = "Paused. It will carry on when you're online." }
        }
        ready = true; heard = []
        Self.trace("begins, away \(away), iOS has \(tasks.map { "\($1.count) at \(brought($0) / 1_000_000) MB" })")
        resumeWaiting()
        if !away { comesBack() }
        saysReady()
        wokenFor()
    }

    private func looks(at path: NWPath) {
        let any = path.status == .satisfied, was = online
        if noInternet == any { noInternet = !any }
        online = any && (onMobile || !path.usesInterfaceType(.cellular)); onlyMobile = any && !online
        if online { if !was { resumeWaiting() } } else if onlyMobile, let (key, f) = own {
            f.stop(); own = nil; asker?.cancel()
            interrupted(key: key, resume: nil)
        }
        // (What iOS fetches it was asked for with or without mobile data. What's asked for without waits by itself; the rest is asked for again.)
        if onlyMobile { for (key, all) in tasks where all.contains(where: { $0.originalRequest?.allowsCellularAccess != false }) { queueAgain(key) }; startNext() }
    }

    // MARK: queries

    /// What comes in is paid for by the byte: mobile data, or another phone's.
    var costs: Bool { let p = network.currentPath; return p.isExpensive || p.isConstrained }
    /// What the phone is online with.
    var line: String {
        let p = network.currentPath
        return (p.status != .satisfied ? "no internet" : p.usesInterfaceType(.wifi) ? "Wi-Fi" : p.usesInterfaceType(.cellular) ? "mobile data" : "a cable") + (p.isConstrained ? ", low data mode" : "")
    }

    var lineKind: Checkup.Line {
        let p = network.currentPath
        return p.status != .satisfied ? .none : p.usesInterfaceType(.wifi) ? .wifi : p.usesInterfaceType(.cellular) ? .mobile : .cable
    }
    /// The phone was told to be sparing with it.
    var saves: Bool { network.currentPath.isConstrained }

    func record(_ ref: MediaRef) -> DownloadRecord? { records.first { $0.id == ref.key } }

    /// The saved file for an item, if it has finished downloading.
    func localURL(_ ref: MediaRef) -> URL? {
        guard let r = record(ref), r.isDone else { return nil }
        let url = Self.folder.appendingPathComponent(r.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func isRunning(_ ref: MediaRef) -> Bool { isRunning(ref.key) }
    private func isRunning(_ key: String) -> Bool { tasks[key] != nil || own?.key == key || placing > 0 && progress[key] != nil }
    /// Something is being saved at the moment.
    var isBusy: Bool { own != nil || !tasks.isEmpty }

    var totalBytes: Int64 { records.filter(\.isDone).reduce(0) { $0 + $1.bytes } }

    /// How much room the phone has for downloads, 0 if it doesn't say.
    static var room: Int64 {
        #if canImport(Darwin)
        return (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        #else
        return 0
        #endif
    }

    // MARK: actions

    /// Starts downloading `item` from the first address that is a plain file (live streams and HLS can't be saved).
    func start(_ item: PlayItem, urls: [String]) throws {
        guard [.movie, .episode, .catchup].contains(item.ref.kind) else {
            throw UserFacingError("Only movies, episodes and recordings can be downloaded.")
        }
        let tape = item.ref.kind == .catchup
        var plain = (tape ? Catchup.whole(urls) : urls.filter { !Self.isStreamingOnly($0) }).compactMap { URL(string: $0) }.filter { $0.scheme?.lowercased().hasPrefix("http") == true }
        guard !plain.isEmpty else {
            throw UserFacingError(tape ? "This channel's recordings can be watched, but not downloaded." : "This video is only available as a stream, so it can't be downloaded.")
        }
        let url = plain.removeFirst()
        if isRunning(item.ref.key) { return }
        var rec = record(item.ref) ?? DownloadRecord(ref: item.ref, title: item.title, subtitle: item.subtitle,
                                                     image: item.image, parentId: item.parentId, addedAt: nowMs())
        rec.poster = item.poster.isBlank ? nil : item.poster
        rec.failure = ""
        rec.fileName = ""
        rec.waitingForNetwork = nil
        rec.queued = true; rec.minutes = nil
        addresses[rec.id] = url; others[rec.id] = plain.isEmpty || !tape ? nil : plain; guesses[rec.id] = nil
        pendingExt[rec.id] = Self.fileExtension(url, fallback: item.ref.ext)
        retries[rec.id] = 0; refusals[rec.id] = nil
        // New ones go to the end of the queue; the list shows the newest first.
        records = [rec] + records.filter { $0.id != rec.id }
        save()
        startNext()
    }

    /// Where each waiting file is. Kept in memory only, because addresses contain the provider login.
    private var addresses: [String: URL] = [:]
    /// A recording may be at another address instead, where it's called by another time.
    private var others: [String: [URL]] = [:]
    /// Asks the app for a waiting file's address again after a restart.
    var addressFor: ((MediaRef) -> URL?)? { didSet { Self.trace("addresses can be asked for") } }
    /// A server has said how big a film is.
    var onSize: ((String, Int64) -> Void)?

    private var oldestQueued: DownloadRecord? { records.last { $0.isQueued && !isRunning($0.id) } }

    private func request(_ rec: DownloadRecord) -> URLRequest? {
        guard let url = addresses[rec.id] ?? addressFor?(rec.ref) else { return nil }
        if pendingExt[rec.id] == nil { pendingExt[rec.id] = Self.fileExtension(url, fallback: rec.ref.ext) }
        var r = URLRequest(url: url)
        r.allowsCellularAccess = onMobile
        r.setValue(rec.ref.userAgent.ifBlank(Http.userAgent), forHTTPHeaderField: "User-Agent")
        if !rec.ref.referrer.isBlank { r.setValue(rec.ref.referrer, forHTTPHeaderField: "Referer") }
        return r
    }

    /// Starts the next waiting download, if nothing else is using the connection.
    func startNext() {
        // (Without an address the playlists may still be loading; it's tried again when they're ready.)
        guard ready, !held, tasks.isEmpty, own == nil, placing == 0, let rec = oldestQueued, let request = request(rec) else { return }
        starts(rec.id)
        if let data = resumeData(rec.id) {
            // Part of it was saved by iOS's downloader (or by an earlier version of the app), and only that can go on with it.
            clearResumeData(rec.id)
            send([(useDirect.contains(rec.id) ? direct : session).downloadTask(withResumeData: data)], rec.id)
        } else if away, !staysOn { give(rec, request) } else { fetch(rec, request) }
    }

    private func starts(_ key: String) {
        if let i = records.firstIndex(where: { $0.id == key }) {
            records[i].queued = nil
            records[i].waitingForNetwork = nil
            records[i].failure = ""
        }
        progress[key] = -1
        save()
    }

    // MARK: fetched by the app itself

    private func fetch(_ rec: DownloadRecord, _ request: URLRequest) {
        let key = rec.id
        let f = Fetcher(request, file: Self.partial(key), notes: Self.notes(key), most: 1, onChange: { [weak self] in self?.goesOn(key, $0) }, onEnd: { [weak self] in self?.ended(key, $0) })
        own = (key, f); cameBack = nil
        f.start()
        // Once it's under way: as many more as the subscription has to spare.
        asks(after: 2)
    }

    /// How many connections there are to spare, now and then again.
    private func asks(after: Double) {
        asker?.cancel()
        guard let key = own?.key, let ref = record(key: key)?.ref else { return }
        asker = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(after * 1e9))
            while !Task.isCancelled {
                guard let self, self.own?.key == key else { return }
                let mine = max(1, self.haste[key]?.lanes ?? 1), c = self.wished > 0 ? nil : await self.connections?(ref)
                guard !Task.isCancelled, let own = self.own, own.key == key else { return }
                let most = !self.watching.isEmpty ? 1 : self.wished > 0 ? self.wished : c.map { Lanes.count(allowed: $0.allowed, others: $0.used - mine) } ?? 1
                Self.trace("\(c.map { "\($0.allowed) connections, \($0.used) in use, \(mine) for this" } ?? "how many connections there are isn't known"): now \(most)")
                own.fetcher.most = most
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    private func goesOn(_ key: String, _ n: Fetcher.Now) {
        guard own?.key == key else { return }
        if n.speed > 0 { refusals[key] = nil }
        ownSpeed = ownSpeed == 0 ? n.speed : ownSpeed + (n.speed - ownSpeed) * 0.05
        let size = n.size > 0 ? n.size : guess(key, n.bytes)
        haste[key] = Haste(speed: n.speed, left: max(0, size - n.bytes), lanes: n.lanes, waits: n.waits)
        updateProgress(key: key, written: n.bytes, expected: size, sure: n.size > 0)
    }

    private func ended(_ key: String, _ end: Fetcher.End) {
        guard own?.key == key else { return }
        own = nil; asker?.cancel()
        if end != .whole, isElsewhere(end), looksElsewhere(key) { return }
        switch end {
        case .whole: complete(key)
        case .refused(let code):
            // Somebody may be watching on another device. Where some of it came already it's only a matter of waiting.
            let n = (refusals[key] ?? 0) + 1; refusals[key] = n
            if [401, 403, 429].contains(code), n <= (Fetcher.pieces(Self.notes(key), of: Self.partial(key)).bytes > 0 ? 80 : 3) {
                return interrupted(key: key, resume: nil, because: "Your provider has no connection free at the moment. It's tried again by itself.", after: 90)
            }
            failed(key: key, message: code == 401 || code == 403 ? "Your provider refused the download (\(code)). It may be busy with something else you're watching, or your subscription doesn't allow downloads."
                : "Your provider's server answered \(code). Try again later.")
        case .lost(let offline):
            if offline || !online || tryAgain(key) { interrupted(key: key, resume: nil) } else { failed(key: key, message: "The download stopped: the connection was lost. Tap to try again.") }
        case .noRoom(let more):
            failed(key: key, message: more > 0 ? "There isn't enough room on this phone. \(ByteCountFormatter.string(fromByteCount: more, countStyle: .file)) more would be needed." : "The video couldn't be saved. Check there's enough free space.")
        case .noVideo: failed(key: key, message: isTape(key) ? Self.noTape : "The download didn't contain a video. Try again later.")
        case .gone: failed(key: key, message: isTape(key) ? Self.noTape : "Your provider doesn't have this film any more (404).")
        }
    }

    // MARK: recordings from catch-up

    private static let noTape = "Your provider doesn't have this recording, or not any more."
    private func isTape(_ key: String) -> Bool { record(key: key)?.ref.kind == .catchup }
    private func isElsewhere(_ e: Fetcher.End) -> Bool { if case .refused(let c) = e { return c >= 500 || c == 400 }; return e == .gone || e == .noVideo }
    /// It isn't there: then at the next address that it could be at.
    private func looksElsewhere(_ key: String) -> Bool {
        guard var more = others[key], !more.isEmpty, let i = records.firstIndex(where: { $0.id == key }) else { return false }
        addresses[key] = more.removeFirst(); others[key] = more
        try? FileManager.default.removeItem(at: Self.partial(key)); try? FileManager.default.removeItem(at: Self.notes(key))
        progress[key] = nil; haste[key] = nil; records[i].queued = true
        save()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.startNext() }
        return true
    }
    /// Nobody says how large a recording is. How much time is in what has come of it tells.
    private var guesses: [String: (size: Int64, at: Int64)] = [:]
    private func guess(_ key: String, _ written: Int64) -> Int64 {
        guard let r = record(key: key), r.ref.kind == .catchup else { return 0 }
        if let g = guesses[key], written < g.at + max(12_000_000, g.at / 6) { return max(g.size, written) }
        guard let s = TsClock.seconds(Self.partial(key), bytes: written), let all = TsClock.whole(bytes: written, seconds: s, length: Double(Catchup.lengthMs(id: r.ref.id, m3u: false)) / 1000) else { return guesses[key]?.size ?? 0 }
        guesses[key] = (all, written)
        return all
    }
    /// Whether enough of a recording came to be worth keeping. How many minutes it is, if not all of them.
    private func measure(_ key: String, _ file: URL, _ bytes: Int64) -> (keeps: Bool, minutes: Int?) {
        guard let r = record(key: key), r.ref.kind == .catchup, let s = TsClock.seconds(file, bytes: bytes) else { return (true, nil) }
        let length = Double(Catchup.lengthMs(id: r.ref.id, m3u: false)) / 1000
        // (Providers cut a minute here and there.)
        if length <= 0 || s > length * 0.93 - 60 { return (true, nil) }
        return (s > length * 0.4, Int((s / 60).rounded()))
    }

    /// All of it is there.
    private func complete(_ key: String) {
        let name = Self.safeName(key, ext: extensionFor(key: key, url: nil)), dest = Self.folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: Self.partial(key), to: dest) } catch { return failed(key: key, message: "The video couldn't be saved. Check there's enough free space.") }
        try? FileManager.default.removeItem(at: Self.notes(key))
        finished(key: key, fileName: name, bytes: (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? 0)
    }

    /// Where a film is put together, and where it's noted what of it is there.
    private static func partial(_ key: String) -> URL { folder.appendingPathComponent(stableId(key) + ".part") }
    private static func notes(_ key: String) -> URL { folder.appendingPathComponent(stableId(key) + ".notes") }

    // MARK: fetched by iOS

    /// What a task of iOS's downloader brings: of which film, and which part of it if not the whole.
    fileprivate static func part(_ t: URLSessionTask) -> (key: String?, span: Pieces.Span?) {
        guard let all = t.taskDescription?.split(separator: "\n").map(String.init), let key = all.first else { return (nil, nil) }
        let n = all.count > 1 ? all[1].split(separator: "-").compactMap { Int64($0) } : []
        return (key, n.count == 2 ? Pieces.Span(from: n[0], to: n[1]) : nil)
    }
    /// Ends one on purpose: without its name nothing that it still says counts.
    private static func stop(_ t: URLSessionDownloadTask) { t.taskDescription = nil; t.cancel() }

    private func send(_ all: [URLSessionDownloadTask], _ key: String) {
        // The task carries the record key so it can be matched again after the app restarts.
        for t in all where t.taskDescription == nil { t.taskDescription = key }
        tasks[key] = all
        for t in all { t.resume() }
    }

    /// iOS's downloader is to fetch it, or what's still missing of it: that goes on when the app is closed. `later`: not before so many
    /// seconds from now.
    private func give(_ rec: DownloadRecord, _ request: URLRequest, lanes: Int = 1, later: Double = 0) {
        var request = request
        request.networkServiceType = .responsiveData
        let p = Fetcher.pieces(Self.notes(rec.id), of: Self.partial(rec.id)), via = useDirect.contains(rec.id) ? direct : session!
        if p.isWhole { return complete(rec.id) }
        let all = p.bytes > 0 ? p.gaps.prefix(max(1, lanes)).map { ask(rec, request, $0) } : [via.downloadTask(with: request)]
        if later > 0 { for t in all { t.earliestBeginDate = Date().addingTimeInterval(later) } }
        send(all, rec.id)
    }
    private func ask(_ rec: DownloadRecord, _ request: URLRequest, _ g: Pieces.Span) -> URLSessionDownloadTask {
        var r = request
        r.setValue("bytes=\(g.from)-\(g.to - 1)", forHTTPHeaderField: "Range"); r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let t = (useDirect.contains(rec.id) ? direct : session!).downloadTask(with: r)
        t.taskDescription = "\(rec.id)\n\(g.from)-\(g.to)"; t.countOfBytesClientExpectsToReceive = g.count
        return t
    }

    /// The app is about to leave the screen, for a moment or for good.
    private func leaves() {
        away = true; cameBack = nil; eventsOver = false
        handsOver()
    }
    private func handsOver() {
        // (Where iOS's downloader doesn't manage it, the app goes on for as long as it may.)
        guard let (key, f) = own, let rec = record(key: key), let request = request(rec) else { return }
        #if os(iOS)
        // The provider may still count the last connection: then it's asked again in a moment, and that takes a little time.
        lastingOver()
        let time = UIApplication.shared.beginBackgroundTask(withName: "Handing a download over") { [weak self] in self?.lastingOver() }
        lasting = time
        DispatchQueue.main.asyncAfter(deadline: .now() + 24) { [weak self] in if let self, self.lasting == time { self.lastingOver() } }
        #endif
        if useDirect.contains(key) { return }
        let lanes = max(1, haste[key]?.lanes ?? 1)
        f.stop(); own = nil; asker?.cancel(); haste[key] = nil
        give(rec, request, lanes: lanes)
        Self.trace("left with \(tasks[key]?.count ?? 0) for iOS")
        // If there are connections left it begins with the next ones as well: later on, in the background, iOS would let them wait.
        while tasks.values.reduce(0, { $0 + $1.count }) < lanes, let next = oldestQueued, resumeData(next.id) == nil, !useDirect.contains(next.id), let r = self.request(next) {
            starts(next.id)
            give(next, r)
        }
    }
    /// The app was left a moment ago, and may still do something.
    private var hasTime: Bool {
        #if os(iOS)
        return lasting != .invalid
        #else
        return false
        #endif
    }
    #if os(iOS)
    private var lasting = UIBackgroundTaskIdentifier.invalid
    private func lastingOver() {
        guard lasting != .invalid else { return }
        UIApplication.shared.endBackgroundTask(lasting); lasting = .invalid
    }
    #endif

    private func comesBack() {
        away = false; finishedAway = []
        unlocked()
        #if os(iOS)
        lastingOver()
        #endif
        // (Right after a start what iOS finished meanwhile hasn't come in yet: `begins` does this again.)
        guard ready, own == nil, !held else { return }
        // What iOS has of a part is only to be had when it's complete. If that's hardly anything the app fetches it again itself.
        for key in Array(tasks.keys) where brought(key) < max(24_000_000, idle(key)) { queueAgain(key) }
        guard let key = tasks.keys.first else { return startNext() }
        cameBack = (Date(), brought(key))
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, let c = self.cameBack, !self.away, !self.held, self.own == nil, self.tasks[key] != nil else { return }
            // Or if it would be there sooner all the same.
            let got = self.brought(key), speed = Double(got - c.bytes) / max(1, Date().timeIntervalSince(c.clock)), left = Double(self.missing(key))
            if left > 0, self.ownSpeed > 0, (left + Double(got)) / self.ownSpeed < 0.7 * left / max(1, speed) { self.queueAgain(key); self.startNext() }
        }
    }
    /// What's missing of a film and iOS isn't at either, because it wasn't let in.
    private func idle(_ key: String) -> Int64 {
        var p = Fetcher.pieces(Self.notes(key), of: Self.partial(key))
        guard p.bytes > 0, p.size > 0 else { return 0 }
        for t in tasks[key] ?? [] { if let s = Self.part(t).span { p.add(s) } }
        return p.gaps.reduce(0) { $0 + $1.count }
    }
    /// How much iOS has brought of a film so far, and how much it still has to.
    private func brought(_ key: String) -> Int64 { (tasks[key] ?? []).reduce(0) { $0 + $1.countOfBytesReceived } }
    private func missing(_ key: String) -> Int64 { (tasks[key] ?? []).reduce(0) { $0 + max(0, (Self.part($1).span?.count ?? $1.countOfBytesExpectedToReceive) - $1.countOfBytesReceived) } }

    /// iOS wasn't let in: the provider still counts the app's own connections, or somebody else has them now.
    private func refused(_ key: String, _ status: Int, _ span: Pieces.Span?) {
        let n = (refusals[key] ?? 0) + 1; refusals[key] = n
        // Mostly it's over in a moment, and the sooner iOS is asked after the app was left, the less it takes its time.
        let soon = min(20, 1.2 * pow(2, Double(min(n, 6) - 1)))
        if tasks[key] != nil, let span {
            // The other parts go on, and this one is asked for again in a moment.
            DispatchQueue.main.asyncAfter(deadline: .now() + soon) { [weak self] in self?.givesAgain(key, span) }
        } else if tasks[key] == nil {
            guard n <= (Fetcher.pieces(Self.notes(key), of: Self.partial(key)).bytes > 0 ? 80 : 6) else {
                return failed(key: key, message: status < 400 || status == 416 ? "Your provider sent a notice instead of the film. Try again later."
                    : "Your provider refused the download (\(status)). It may be busy with something else you're watching, or your subscription doesn't allow downloads.")
            }
            // The app is asleep in a moment: iOS is to try it again, less and less often, and wakes the app when it's there.
            if away, !staysOn, n > 4 || !hasTime, let rec = record(key: key), let request = request(rec) {
                starts(key)
                Self.trace("refused \(n) times: iOS tries it again later")
                return give(rec, request, later: min(1200, 30 * pow(Double(max(1, n - 3)), 2)))
            }
            interrupted(key: key, resume: nil, because: "Your provider has no connection free at the moment. It's tried again by itself.", after: soon)
        }
    }
    /// One part of several, unless it has come in by now or somebody is at it.
    private func givesAgain(_ key: String, _ span: Pieces.Span) {
        guard let all = tasks[key], own?.key != key, let rec = record(key: key), !rec.isDone, var r = request(rec) else { return }
        var p = Fetcher.pieces(Self.notes(key), of: Self.partial(key))
        for t in all { if let s = Self.part(t).span { p.add(s) } }
        guard p.gaps.contains(where: { $0.from < span.to && $0.to > span.from }) else { return }
        r.networkServiceType = .responsiveData
        tasks[key] = all + [ask(rec, r, span)]
        tasks[key]?.last?.resume()
        Self.trace("asked again for \(span.from / 1_000_000)-\(span.to / 1_000_000)")
    }

    /// iOS isn't to go on with it, and what it had begun of a part is lost.
    private func queueAgain(_ key: String) {
        let all = tasks[key] ?? []
        tasks[key] = nil; progress[key] = nil; haste[key] = nil
        for t in all { Self.stop(t) }
        if let i = records.firstIndex(where: { $0.id == key }) { records[i].queued = true }
        save()
    }

    /// `piece` is a file of our own by now, and its name says what it is.
    private func placePiece(_ piece: URL, _ key: String, _ s: Pieces.Span) {
        placing += 1
        #if os(iOS)
        let time = UIApplication.shared.beginBackgroundTask(withName: "Putting a film together")
        #endif
        disk.async { [self] in
            Fetcher.place(piece, s, in: Self.partial(key), notes: Self.notes(key))
            DispatchQueue.main.async { [self] in
                placing -= 1
                placed(key)
                #if os(iOS)
                UIApplication.shared.endBackgroundTask(time)
                #endif
                wokenFor()
            }
        }
    }
    private func placed(_ key: String) {
        guard let i = records.firstIndex(where: { $0.id == key }), !records[i].isDone else {
            // It isn't wanted any more.
            try? FileManager.default.removeItem(at: Self.partial(key)); try? FileManager.default.removeItem(at: Self.notes(key))
            return startNext()
        }
        guard tasks[key] == nil, own?.key != key, placing == 0 else { return }
        if Fetcher.pieces(Self.notes(key), of: Self.partial(key)).isWhole { return complete(key) }
        // Something is still missing.
        progress[key] = nil
        records[i].queued = true
        save()
        startNext()
    }
    /// Parts that iOS had fetched, and that weren't in their place yet when the app was closed. What nobody wants any more is thrown away.
    private func placeLeftovers() {
        let open = Dictionary(records.filter { !$0.isDone }.map { (stableId($0.id), $0.id) }) { a, _ in a }
        for f in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] where ["piece", "part", "notes", "resume"].contains(f.pathExtension) {
            let n = f.deletingPathExtension().lastPathComponent.split(separator: "~").map(String.init)
            guard let key = n.first.flatMap({ open[$0] }) else { try? FileManager.default.removeItem(at: f); continue }
            guard f.pathExtension == "piece" else { continue }
            guard n.count == 3, let from = Int64(n[1]), let to = Int64(n[2]) else { try? FileManager.default.removeItem(at: f); continue }
            progress[key] = -1
            placePiece(f, key, .init(from: from, to: to))
        }
    }
    /// iOS woke the app for finished downloads: it wants to know when all is done.
    private func wokenFor() {
        guard ready, placing == 0, eventsOver, let done = backgroundCompletion else { return }
        eventsOver = false; backgroundCompletion = nil
        Self.trace("iOS may let the app sleep again")
        done()
    }
    private var eventsOver = false

    /// Downloads wait while something plays from the same one-connection provider, then carry on.
    func hold(_ on: Bool, by player: AnyObject) {
        let was = held
        if on { holders.insert(ObjectIdentifier(player)) } else { holders.remove(ObjectIdentifier(player)) }
        guard held != was else { return }
        if held {
            func waits(_ key: String) {
                progress[key] = nil; haste[key] = nil
                if let i = records.firstIndex(where: { $0.id == key }) { records[i].queued = true }
            }
            if let (key, f) = own { f.stop(); own = nil; asker?.cancel(); waits(key) }
            for (key, all) in tasks {
                tasks[key] = nil
                waits(key)
                for task in all {
                    // (What iOS has of a single part can't be gone on with.)
                    if Self.part(task).span != nil { Self.stop(task); continue }
                    task.taskDescription = nil
                    task.cancel(byProducingResumeData: { [weak self] data in
                        guard let data else { return }
                        DispatchQueue.main.async {
                            guard let self, self.record(key: key)?.isQueued == true, !self.isRunning(key) else { return }
                            self.saveResumeData(data, key: key)
                        }
                    })
                }
            }
            save()
            settles()
        } else {
            // Give the player's connection a moment to close.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startNext() }
        }
    }

    var isHeld: Bool { held }

    /// Something plays from the internet, or doesn't any more.
    func watches(_ on: Bool, by player: AnyObject) {
        if on { watching.insert(ObjectIdentifier(player)) } else { watching.remove(ObjectIdentifier(player)) }
        if on { own?.fetcher.most = 1 } else if watching.isEmpty { asks(after: 3) }
    }
    private func record(key: String) -> DownloadRecord? { records.first { $0.id == key } }

    /// Nothing of an unfinished one is left.
    private func drop(_ key: String) {
        if own?.key == key { own?.fetcher.stop(); own = nil; asker?.cancel() }
        let all = tasks[key] ?? []
        tasks[key] = nil; progress[key] = nil; haste[key] = nil; retries[key] = nil; refusals[key] = nil
        for t in all { Self.stop(t) }
        clearResumeData(key)
        try? FileManager.default.removeItem(at: Self.partial(key)); try? FileManager.default.removeItem(at: Self.notes(key))
        came[key] = nil
    }

    /// Stops these, and what there is of them is gone. Those that are finished stay.
    func cancel(_ refs: MediaRef...) { cancel(refs) }
    func cancel(_ refs: [MediaRef]) { remove(Set(refs.map(\.key)), finished: false) }
    func delete(_ refs: MediaRef...) { delete(refs) }
    func delete(_ refs: [MediaRef]) { remove(Set(refs.map(\.key)), finished: true) }
    func deleteAll() { delete(records.map(\.ref)) }

    private func remove(_ keys: Set<String>, finished: Bool) {
        let gone = records.filter { keys.contains($0.id) && (finished || !$0.isDone) }
        guard !gone.isEmpty else { return }
        // (All of them first: the next one only starts when it's known which are left.)
        for r in gone {
            drop(r.id)
            if r.isDone { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(r.fileName)) }
        }
        let ids = Set(gone.map(\.id))
        records.removeAll { ids.contains($0.id) }
        save()
        startNext()
        settles()
    }

    // MARK: resuming

    private func resumeFile(_ key: String) -> URL { Self.folder.appendingPathComponent(stableId(key) + ".resume") }
    fileprivate func resumeData(_ key: String) -> Data? { try? Data(contentsOf: resumeFile(key)) }
    fileprivate func saveResumeData(_ data: Data, key: String) { try? data.write(to: resumeFile(key), options: .atomic) }
    private func clearResumeData(_ key: String) { try? FileManager.default.removeItem(at: resumeFile(key)) }

    /// Puts every download that was waiting for the internet back in the queue, from where it stopped.
    func resumeWaiting() {
        for i in records.indices where records[i].waitingForNetwork == true && !isRunning(records[i].id) {
            records[i].waitingForNetwork = nil
            records[i].failure = ""
            records[i].queued = true
        }
        save()
        startNext()
    }

    /// The connection dropped: keep what has been downloaded so far and wait for the internet.
    fileprivate func interrupted(key: String, resume: Data?, because: String = "Trying again in a moment…", after: Double = 5) {
        if let resume { saveResumeData(resume, key: key) }
        tasks[key] = nil
        progress[key] = nil; haste[key] = nil
        if let i = records.firstIndex(where: { $0.id == key }) {
            records[i].waitingForNetwork = true
            records[i].failure = online ? because : onlyMobile ? "Waits for Wi-Fi." : "Paused. It will carry on when you're online."
        }
        save()
        // If the internet is still there (a brief drop), carry on in a moment.
        if online { DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in self?.resumeWaiting() } }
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
        guard !unread else { return }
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
        let m = measure(key, Self.folder.appendingPathComponent(fileName), bytes)
        if !m.keeps {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(fileName))
            return failed(key: key, message: "Your provider sent only the first \(m.minutes ?? 0) minutes of it. Try again later.")
        }
        tasks[key] = nil
        progress[key] = nil; haste[key] = nil
        pendingExt[key] = nil
        if let i = records.firstIndex(where: { $0.id == key }) {
            records[i].fileName = fileName
            records[i].bytes = bytes
            records[i].minutes = m.minutes
            records[i].failure = ""
            records[i].queued = nil
        }
        retries[key] = nil
        addresses[key] = nil; others[key] = nil; guesses[key] = nil
        save()
        if away, let r = record(key: key) { finishedAway.append(r) }
        if let c = came[key] { came[key] = (c.first, max(c.last, bytes), bytes) }
        startNext()
        saysReady()
        settles()
    }

    /// With the app closed, once all of them are there: that they are. (Where messages were allowed, for reminders; nobody is asked for this.)
    private func saysReady() {
        #if os(iOS)
        guard ready, away, !isBusy, oldestQueued == nil, let last = finishedAway.last else { return }
        let c = UNMutableNotificationContent()
        c.title = "Ready to watch offline"
        c.body = finishedAway.count == 1 ? called(last) : "\(called(last)) and \(finishedAway.count - 1) more"
        c.sound = .default; c.userInfo = ["page": "downloads"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "downloads", content: c, trigger: nil), withCompletionHandler: nil)
        finishedAway = []
        #endif
    }

    fileprivate func failed(key: String, message: String) {
        for t in tasks[key] ?? [] { Self.stop(t) }
        tasks[key] = nil
        progress[key] = nil; haste[key] = nil
        pendingExt[key] = nil
        if let i = records.firstIndex(where: { $0.id == key }) {
            records[i].failure = message
            records[i].queued = nil
        }
        save()
        startNext()
        saysReady()
        settles()
    }

    /// `sure`: that's how large it is. Otherwise it's a guess.
    fileprivate func updateProgress(key: String, written: Int64, expected: Int64, sure: Bool = true) {
        if written > 5_000_000 { retries[key] = 0 }
        progress[key] = expected > 0 ? min(sure ? 1 : 0.99, Double(written) / Double(expected)) : -1
        let c = came[key]
        came[key] = (min(c?.first ?? written, written), max(c?.last ?? 0, written), max(0, expected))
        if expected > 0, sure, c?.size != expected { onSize?(key, expected) }
        #if os(iOS)
        // Where the app may go on after it's left, iOS shows this. The others are taken to be about as large.
        guard let r = record(key: key), expected > 0 else { return }
        let waiting = records.filter { $0.isQueued }.count, sizes = came.values.map(\.size).filter { $0 > 0 }
        Continued.shared.tell(.init(done: came.values.reduce(0) { $0 + $1.last - $1.first }, left: max(0, expected - written) + Int64(waiting) * (sizes.reduce(0, +) / Int64(max(1, sizes.count))),
                                    title: called(r), detail: ([saying(key)] + (waiting > 0 ? ["\(waiting) more after this"] : [])).joined(separator: ", ")))
        #endif
    }

    /// "43%, 12 MB/s, 3 min left"
    func saying(_ key: String) -> String {
        let waits = haste[key]?.waits == true
        guard let p = progress[key], p >= 0 else {
            if waits { return "Waiting for a free connection" }
            // (How large it is isn't known yet.)
            guard let h = haste[key], h.speed > 1000, let c = came[key], c.last > 1_000_000 else { return "Starting…" }
            return "\(ByteCountFormatter.string(fromByteCount: c.last, countStyle: .file)), \(Lanes.speed(h.speed))"
        }
        if waits { return "\(Int(p * 100))%, waiting for a free connection" }
        var all = ["\(Int(p * 100))%"]
        if let h = haste[key] { if h.speed > 1000 { all.append(Lanes.speed(h.speed)) }; if let l = Lanes.left(h.left, at: h.speed) { all.append(l) } }
        return all.joined(separator: ", ")
    }

    /// Whether anything is left to do.
    private func settles() {
        guard own == nil, tasks.isEmpty, placing == 0, held || !records.contains(where: { $0.isQueued || $0.waitingForNetwork == true }) else { return }
        #if os(iOS)
        let all = came.keys.compactMap { record(key: $0) }, there = all.filter(\.isDone), told = there.isEmpty ? all : there
        Continued.shared.end(held ? "Downloads wait while you watch" : there.isEmpty ? "Download stopped" : "Ready to watch offline", told.count == 1 ? called(told[0]) : told.isEmpty ? "" : "\(told.count) downloads")
        #endif
        if !held { came = [:] }
    }
    #if os(iOS)
    /// What a film or an episode is called in a message.
    private func called(_ r: DownloadRecord) -> String {
        MainActor.assumeIsolated { r.subtitle.isEmpty || r.ref.kind == .movie ? Tidy.film(r.title).title : r.subtitle.plainFacts }
    }
    #endif

    fileprivate func extensionFor(key: String, url: URL?) -> String {
        if let e = pendingExt[key] { return e }
        let fallback = records.first { $0.id == key }?.ref.ext ?? ""
        return url.map { Self.fileExtension($0, fallback: fallback) } ?? (fallback.isEmpty ? "mp4" : fallback)
    }
}

// The session delivers its callbacks on the main queue (see init).
extension DownloadManager: URLSessionDownloadDelegate {
    /// This one of iOS's tasks is over.
    private func over(_ t: URLSessionTask, _ key: String) {
        if !ready { heard.insert(t.taskIdentifier) }
        tasks[key]?.removeAll { $0 === t }
        if tasks[key]?.isEmpty == true { tasks[key] = nil }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // One that was ended on purpose has no name any more. (After a start this can come before it's known what is running, see `init`.)
        let (which, span) = Self.part(downloadTask)
        guard let key = which, record(key: key)?.isDone == false else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let bytes = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? 0
        Self.trace("iOS has fetched \(Self.what(downloadTask)), \(status), \(bytes / 1_000_000) MB, \(ready ? "" : "before it was asked, ")\(tasks[key]?.contains { $0 === downloadTask } == true ? "expected" : "not expected")")
        // Not all that's told as a success is the film (see Notice).
        let answer = downloadTask.response as? HTTPURLResponse, known = Fetcher.pieces(Self.notes(key), of: Self.partial(key)).size
        let size = status == 206 || status == 416 ? answer?.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int64($0) } ?? -1 : bytes
        let notice = (status < 400 || status == 416) && Notice.isOne(size: size, known: known, kind: answer?.mimeType?.lowercased() ?? "", ext: extensionFor(key: key, url: downloadTask.originalRequest?.url))
        // The app is at it itself by now: then only the whole of it is of any use.
        if own?.key == key, status != 200 || notice { return over(downloadTask, key) }
        if notice || [401, 403, 429, 500, 502, 503, 509].contains(status) {
            over(downloadTask, key)
            return refused(key, status, span)
        }
        if status >= 400 { over(downloadTask, key); return looksElsewhere(key) ? () : failed(key: key, message: isTape(key) ? Self.noTape : "Your provider's server answered \(status). Try again later.") }
        // The temporary file is deleted when this method returns, so move it now.
        if let span, status == 206 {
            over(downloadTask, key)
            let piece = Self.folder.appendingPathComponent("\(stableId(key))~\(span.from)~\(span.to).piece")
            try? FileManager.default.removeItem(at: piece)
            if bytes == span.count, (try? FileManager.default.moveItem(at: location, to: piece)) != nil { return placePiece(piece, key, span) }
            // Not what was asked for: then it's fetched again.
            return tryAgain(key) ? placed(key) : failed(key: key, message: "The video couldn't be saved. Try again later.")
        }
        let name = Self.safeName(key, ext: extensionFor(key: key, url: downloadTask.originalRequest?.url)), dest = Self.folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: location, to: dest) } catch { return failed(key: key, message: "The video couldn't be saved. Check there's enough free space.") }
        over(downloadTask, key)
        if own?.key == key { own?.fetcher.stop(); own = nil; asker?.cancel() }
        for t in tasks[key] ?? [] { Self.stop(t) }
        try? FileManager.default.removeItem(at: Self.partial(key)); try? FileManager.default.removeItem(at: Self.notes(key))
        finished(key: key, fileName: name, bytes: bytes)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = Self.part(downloadTask).key, tasks[key] != nil else { return }
        // (It's told many times a second.)
        let now = Date(), got = brought(key)
        // (What a refusal says is told here as well, and it can be a short film.)
        if totalBytesWritten > 20_000_000 { refusals[key] = nil }
        if pace.key != key || got < pace.bytes { pace = (key, got, .distantPast, Pace()) }
        guard now.timeIntervalSince(pace.last) > 0.5 else { return }
        pace.of.came(got - pace.bytes, clock: now.timeIntervalSinceReferenceDate); pace.bytes = got; pace.last = now
        let p = Self.part(downloadTask).span == nil ? nil : Fetcher.pieces(Self.notes(key), of: Self.partial(key))
        let written = p.map { $0.bytes + got } ?? totalBytesWritten, said = p?.size ?? totalBytesExpectedToWrite, expected = said > 0 ? said : max(guesses[key]?.size ?? 0, 0)
        haste[key] = Haste(speed: pace.of.speed(over: 8, clock: now.timeIntervalSinceReferenceDate), left: max(0, expected - written), lanes: tasks[key]?.count ?? 1)
        updateProgress(key: key, written: written, expected: expected, sure: said > 0)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // (Not one that was ended on purpose: that has no name any more.)
        guard let error, let key = Self.part(task).key, record(key: key)?.isDone == false else { return }
        over(task, key)
        let ns = error as NSError
        Self.trace("iOS couldn't fetch \(Self.what(task)): \(ns.domain) \(ns.code)")
        if own?.key == key { return }
        // Progress so far, if the server allows carrying on later.
        if Self.part(task).span == nil, let data = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, records.contains(where: { $0.id == key }) {
            interrupted(key: key, resume: data)
            return
        }
        // iOS ends them all when somebody swipes the app away.
        if ns.code == NSURLErrorCancelled { if tasks[key] == nil, placing == 0 { interrupted(key: key, resume: nil) }; return }
        lastFailure = "\(ns.domain) \(ns.code) \(ns.userInfo[NSUnderlyingErrorKey] ?? "")"
        // Not a network problem: the background downloader itself gave up, so do this one directly.
        if ![NSURLErrorNotConnectedToInternet, NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost].contains(ns.code) { useDirect.insert(key) }
        // The others go on.
        if tasks[key] != nil { return }
        if tryAgain(key) { interrupted(key: key, resume: nil); return }
        failed(key: key, message: "The download stopped: \((Http.friendly(error) as? UserFacingError)?.message ?? "The connection was lost.") Tap to try again.")
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        eventsOver = true
        wokenFor()
    }
}

extension DownloadManager {
    #if DEBUG
    /// What happened and when, over several starts of the app (Documents/downloads.txt).
    static func trace(_ s: String) {
        let f = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("downloads.txt")
        let d = Data((String(format: "%.2f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) + s + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: f) }
    }
    #else
    @inline(__always) static func trace(_ s: @autoclosure () -> String) {}
    #endif
    /// "a1b2 0-200"
    static func what(_ t: URLSessionTask) -> String {
        let n = part(t)
        return "\(n.key.map { stableId($0).suffix(4) } ?? "one that was ended")" + (n.span.map { " \($0.from / 1_000_000)-\($0.to / 1_000_000)" } ?? "")
    }
}

#if DEBUG
extension DownloadManager {
    /// For a picture of the home without internet.
    func pretend(offline: Bool) { noInternet = offline }
    /// For a picture of the page: one that's being saved, one that waits, one that's there, and a series of which the last episode waits.
    func pretend(_ films: [Movie], _ episodes: [PlayItem]) {
        records = films.prefix(3).enumerated().map { i, m in
            DownloadRecord(ref: m.ref, title: m.name, image: m.poster, fileName: i == 2 ? "there.mkv" : "", bytes: i == 2 ? 2_140_000_000 : 0, addedAt: nowMs(), queued: i == 1 ? true : nil)
        }
        let show = episodes.enumerated().map { i, e in
            DownloadRecord(ref: e.ref, title: e.title, subtitle: e.subtitle, image: e.image, parentId: e.parentId, poster: e.poster, fileName: i < episodes.count - 1 ? "there.mkv" : "", bytes: 640_000_000 + Int64(i % 3) * 31_000_000, addedAt: nowMs(), queued: i == episodes.count - 1 ? true : nil)
        }
        records.insert(contentsOf: show.reversed(), at: min(2, records.count))
        guard let first = records.first else { return }
        progress = [first.id: 0.43]; haste = [first.id: Haste(speed: 12_400_000, left: 2_230_000_000, lanes: 3)]
    }
}
#endif
