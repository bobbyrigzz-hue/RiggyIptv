// What an iPhone does around the downloads (Shared/Data/Downloads.swift): its own downloader, which goes on when the app is closed, whether the
// app is open, what sort of line there is, messages, and going on after the app is left. Only as much of it as the tests need.
import Foundation
import FoundationNetworking

// MARK: iOS's own downloader

/// One of its downloads. It outlives the app.
final class Job: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static nonisolated(unsafe) var all: [Job] = [], next = 1
    let request: URLRequest, id: Int, mine: Bool
    var name: String?, received: Int64 = 0, expected: Int64 = -1, response: URLResponse?, error: NSError?, over = false, told = false, begun = false
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("job-\(UUID().uuidString)")
    private var out: FileHandle?, session: URLSession?, tries = 0
    weak var handle: PhoneTask?
    /// It's not to begin before that. (Here a minute is a second.)
    var notBefore: Date?
    init(_ r: URLRequest, mine: Bool) { request = r; self.mine = mine; id = Job.next; Job.next += 1; super.init(); Job.all.append(self) }
    func go() {
        guard !begun else { return }
        begun = true
        let wait = (notBefore?.timeIntervalSinceNow ?? 0) / 60
        if wait > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in if !over { ask() } } } else { ask() }
    }
    private func ask() {
        FileManager.default.createFile(atPath: file.path, contents: nil); out = try? FileHandle(forWritingTo: file); received = 0
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 30
        session = URLSession(configuration: c, delegate: self, delegateQueue: .main)
        var r = request; r.timeoutInterval = 30
        session?.dataTask(with: r).resume()
    }
    func end(_ e: NSError?) { guard !over else { return }; over = true; error = e; try? out?.close(); session?.invalidateAndCancel(); session = nil; tell() }
    func tell() {
        guard over, !told, let h = handle, let s = h.session, s.open else { return }
        told = true
        DispatchQueue.main.async { [self] in
            h.state = .completed
            if error == nil { s.delegate?.urlSession(s, downloadTask: h, didFinishDownloadingTo: file); try? FileManager.default.removeItem(at: file) }
            s.delegate?.urlSession(s, task: h, didCompleteWithError: error)
            Job.all.removeAll { $0 === self }
            s.looks()
        }
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        response = r; expected = r.expectedContentLength; completionHandler(.allow)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) {
        guard !over else { return }
        out?.write(d); received += Int64(d.count)
        if let h = handle, let s = h.session, s.open { s.delegate?.urlSession(s, downloadTask: h, didWriteData: Int64(d.count), totalBytesWritten: received, totalBytesExpectedToWrite: expected) }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        guard !over, s === session else { return }
        // It tries again by itself when the line is cut.
        if e != nil || expected >= 0 && received < expected { tries += 1; if tries < 30 { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in if !over { ask() } } } }
        end(e.map { $0 as NSError })
    }
}
class PhoneTask: NSObject {
    enum State: Int { case running, suspended, canceling, completed }
    let job: Job
    weak var session: PhoneSession?
    var state = State.suspended
    init(_ j: Job, _ s: PhoneSession) { job = j; session = s; super.init(); j.handle = self; if j.begun { state = j.over ? .completed : .running } }
    var taskIdentifier: Int { job.id }
    var taskDescription: String? { get { job.name } set { job.name = newValue } }
    var originalRequest: URLRequest? { job.request }
    var response: URLResponse? { job.response }
    var countOfBytesReceived: Int64 { job.received }
    var countOfBytesExpectedToReceive: Int64 { job.expected }
    var countOfBytesClientExpectsToReceive: Int64 = -1
    var earliestBeginDate: Date? { get { job.notBefore } set { job.notBefore = newValue } }
    func resume() { state = .running; job.go() }
    func cancel() { state = .canceling; job.end(NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)) }
    func cancel(byProducingResumeData f: @escaping (Data?) -> Void) { cancel(); f(nil) }
}
typealias PhoneDownload = PhoneTask
final class PhoneConfiguration {
    let id: String?
    var isDiscretionary = true, sessionSendsLaunchEvents = false, allowsCellularAccess = true, networkServiceType = URLRequest.NetworkServiceType.default
    init(_ i: String?) { id = i }
    static func background(withIdentifier i: String) -> PhoneConfiguration { .init(i) }
    static var `default`: PhoneConfiguration { .init(nil) }
}
let NSURLSessionDownloadTaskResumeData = "NSURLSessionDownloadTaskResumeData"
protocol PhoneDelegate: AnyObject {
    func urlSession(_ session: PhoneSession, downloadTask: PhoneTask, didFinishDownloadingTo location: URL)
    func urlSession(_ session: PhoneSession, downloadTask: PhoneTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64)
    func urlSession(_ session: PhoneSession, task: PhoneTask, didCompleteWithError error: Error?)
    func urlSessionDidFinishEvents(forBackgroundURLSession session: PhoneSession)
}
final class PhoneSession {
    /// How it's told what happened while the app was closed: before it's known what there was, or after that. And whether what's over is still named then.
    static nonisolated(unsafe) var tellsFirst = true, namesThoseOver = false
    weak var delegate: (any PhoneDelegate)?
    let config: PhoneConfiguration
    /// The app is closed when it isn't.
    var open = true
    static nonisolated(unsafe) var all: [PhoneSession] = []
    private var handles: [PhoneTask] = []
    init(configuration: PhoneConfiguration, delegate d: any PhoneDelegate, delegateQueue: OperationQueue?) {
        config = configuration; delegate = d; Self.all.append(self)
        guard configuration.id != nil else { return }
        // Those from before the app was closed.
        for j in Job.all where j.mine && !j.told { handles.append(PhoneTask(j, self)) }
        let events = { [self] in for h in handles { h.job.tell() } }
        if Self.tellsFirst { events() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: events) }
    }
    func downloadTask(with r: URLRequest) -> PhoneTask { let t = PhoneTask(Job(r, mine: config.id != nil), self); handles.append(t); return t }
    func downloadTask(withResumeData d: Data) -> PhoneTask { fatalError("there is none here") }
    func getAllTasks(completionHandler f: @escaping ([PhoneTask]) -> Void) {
        let all = handles.filter { Self.namesThoseOver || !$0.job.over }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { f(all) }
    }
    /// When all of them are over the app is told, and it's woken for that when it's in the background.
    func looks() { if config.id != nil, open, Job.all.allSatisfy({ !$0.mine || $0.told }) { delegate?.urlSessionDidFinishEvents(forBackgroundURLSession: self) } }
}

// MARK: the app

struct UIBackgroundTaskIdentifier: Hashable { var n: Int; static let invalid = UIBackgroundTaskIdentifier(n: 0) }
final class UIApplication {
    enum State { case active, inactive, background }
    static let shared = UIApplication()
    static let willResignActiveNotification = Notification.Name("resign"), didBecomeActiveNotification = Notification.Name("active"), protectedDataDidBecomeAvailableNotification = Notification.Name("unlocked")
    var applicationState = State.active, n = 0
    func beginBackgroundTask(withName: String, expirationHandler: (() -> Void)? = nil) -> UIBackgroundTaskIdentifier { n += 1; return .init(n: n) }
    func endBackgroundTask(_ i: UIBackgroundTaskIdentifier) {}
}
struct NWPath {
    enum Status { case satisfied, unsatisfied }
    enum Kind { case cellular, wifi }
    var status = Status.satisfied, kind = Kind.wifi
    func usesInterfaceType(_ k: Kind) -> Bool { kind == k }
    var isExpensive: Bool { kind == .cellular }; var isConstrained: Bool { false }
}
final class NWPathMonitor {
    static nonisolated(unsafe) weak var last: NWPathMonitor?
    static nonisolated(unsafe) var now = NWPath() { didSet { last?.pathUpdateHandler?(now) } }
    var pathUpdateHandler: ((NWPath) -> Void)?
    var currentPath: NWPath { Self.now }
    init() { Self.last = self }
    func start(queue: DispatchQueue) { queue.async { self.pathUpdateHandler?(Self.now) } }
}
final class UNMutableNotificationContent { enum Sound { case `default` }; var title = "", body = "", sound = Sound.default, userInfo: [String: Any] = [:] }
final class UNNotificationRequest { let content: UNMutableNotificationContent; init(identifier: String, content: UNMutableNotificationContent, trigger: Int?) { self.content = content } }
final class UNUserNotificationCenter {
    static let center = UNUserNotificationCenter()
    static func current() -> UNUserNotificationCenter { center }
    var said: [String] = []
    func add(_ r: UNNotificationRequest, withCompletionHandler: ((Error?) -> Void)?) { said.append("\(r.content.title): \(r.content.body)") }
}
struct NameParts2 { var title: String }
@MainActor enum Tidy { static func film(_ n: String) -> NameParts2 { .init(title: n) } }
extension String { var plainFacts: String { self } }
enum Http { static let userAgent = "RiggyIPTV"; static func friendly(_ e: Error) -> Error { e } }
struct PlayItem { var ref: MediaRef, title: String, subtitle = "", image = "", parentId = "", poster = "" }
enum DemoMode { static func value(_ s: String) -> String? { nil } }

// MARK: going on after the app is left

class BGTask: NSObject { var expirationHandler: (() -> Void)?; var over: Bool?; func setTaskCompleted(success: Bool) { over = success } }
final class BGContinuedProcessingTask: BGTask {
    var title = "", subtitle = "", progress = Progress(totalUnitCount: 0), titles: [String] = []
    func updateTitle(_ t: String, subtitle s: String) { title = t; subtitle = s; if titles.last != t { titles.append(t) } }
}
class BGTaskRequest: NSObject {}
final class BGContinuedProcessingTaskRequest: BGTaskRequest {
    enum Strategy { case fail, queue }
    var strategy = Strategy.queue; let title: String
    init(identifier: String, title: String, subtitle: String) { self.title = title }
}
final class BGTaskScheduler: @unchecked Sendable {
    static let shared = BGTaskScheduler()
    var allowed = false, begin: ((BGTask) -> Void)?, now: BGContinuedProcessingTask?, asked = 0
    func register(forTaskWithIdentifier: String, using: DispatchQueue?, launchHandler: @escaping (BGTask) -> Void) -> Bool { begin = launchHandler; return true }
    func submit(_ r: BGTaskRequest) throws {
        asked += 1
        guard allowed else { throw NSError(domain: "BGTaskSchedulerErrorDomain", code: 4) }
        DispatchQueue.main.async { [self] in let t = BGContinuedProcessingTask(); now = t; begin?(t) }
    }
}

// MARK: what the screen listens to

protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<T> { var wrappedValue: T; init(wrappedValue: T) { self.wrappedValue = wrappedValue } }
