import Foundation
#if os(iOS)
import BackgroundTasks
import UIKit

/// Lets the app go on with its downloads after it's left. iOS shows how far they are, on the lock screen and in the Dynamic Island, where
/// they can be stopped as well. It's asked for while the app is open, and it's over when nothing is left to do or nothing moves any more.
///
/// From iOS 27 on: before that it was ended whenever the phone was locked, with a mark that something had failed. Used from the main thread.
final class Continued {
    static let shared = Continued()
    private static let id = "com.riggyiptv.app.saving"
    struct Now: Equatable {
        /// What came in since it began, and what's still to come.
        var done: Int64 = 0, left: Int64 = 0
        var title = "", detail = ""
    }
    /// iOS doesn't let the app go on: somebody stopped it there, it's needed for something else, or nothing has moved for a while.
    var onEnd: (() -> Void)?
    private var task: BGTask?, known = false, asked: Date?, notBefore = Date.distantPast
    private var now: Now?, moved = Date(), worded = Date.distantPast, watch: Timer?

    var isOn: Bool { task != nil }

    private static var fits: Bool {
        if #available(iOS 27, *) { return true }
        #if DEBUG
        if #available(iOS 26, *) { return DemoMode.value("-continued") != nil }
        #endif
        return false
    }

    /// Only possible before the app's start is over.
    func register() {
        // (iOS ends an app that asks for a name which isn't in its Info.plist.)
        guard Self.fits, !known, (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.contains(Self.id) == true else { return }
        known = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.id, using: .main) { [weak self] t in
            if let self { self.begins(t) } else { t.setTaskCompleted(success: true) }
        }
        DownloadManager.trace("going on after it's left: \(known ? "possible" : "not possible")")
    }

    /// How far it is. The first time it's told, iOS is asked.
    func tell(_ n: Now) {
        if n.done != now?.done { moved = Date() }
        now = n
        if task != nil { show() } else { ask() }
    }

    /// Nothing is left to do.
    func end(_ title: String, _ detail: String) {
        now = nil
        guard let t = task else { return }
        task = nil; watch?.invalidate()
        close(t, title, detail)
    }

    private func ask() {
        guard known, let now, Date() >= notBefore, asked.map({ Date().timeIntervalSince($0) > 60 }) ?? true, UIApplication.shared.applicationState == .active else { return }
        guard #available(iOS 26, *) else { return }
        asked = Date()
        let r = BGContinuedProcessingTaskRequest(identifier: Self.id, title: now.title, subtitle: now.detail)
        r.strategy = .fail
        // (That can take a moment.)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do { try BGTaskScheduler.shared.submit(r) } catch {
                DownloadManager.trace("iOS doesn't let the app go on: \(error)")
                DispatchQueue.main.async { self?.asked = nil; self?.notBefore = Date().addingTimeInterval(120) }
            }
        }
    }

    private func begins(_ t: BGTask) {
        asked = nil
        // Everything may be done by now.
        guard task == nil, now != nil else { return t.setTaskCompleted(success: true) }
        DownloadManager.trace("the app may go on")
        task = t; moved = Date(); worded = .distantPast
        t.expirationHandler = { [weak self] in DispatchQueue.main.async { self?.over("iOS ended it") } }
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            // iOS asks whoever holds the phone about one that seems to be stuck.
            if let self, Date().timeIntervalSince(self.moved) > 24 { self.over("nothing moves") }
        }
        show()
    }

    private func over(_ why: String) {
        guard let t = task else { return }
        DownloadManager.trace("the app can't go on: \(why)")
        task = nil; watch?.invalidate(); notBefore = Date().addingTimeInterval(20)
        close(t, "Downloads go on in the background", now?.title ?? "")
        onEnd?()
    }

    private func show() {
        guard #available(iOS 26, *), let c = task as? BGContinuedProcessingTask, let now else { return }
        c.progress.totalUnitCount = max(1, now.done + now.left)
        c.progress.completedUnitCount = now.done
        if Date().timeIntervalSince(worded) > 2.5 { worded = Date(); c.updateTitle(now.title, subtitle: now.detail) }
    }

    /// (One that isn't finished stays on the screen as failed.)
    private func close(_ t: BGTask, _ title: String, _ detail: String) {
        if #available(iOS 26, *), let c = t as? BGContinuedProcessingTask {
            c.updateTitle(title, subtitle: detail)
            c.progress.completedUnitCount = c.progress.totalUnitCount
        }
        t.setTaskCompleted(success: true)
    }
}
#endif
