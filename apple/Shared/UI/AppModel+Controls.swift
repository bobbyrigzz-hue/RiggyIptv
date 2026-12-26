import Foundation
import SwiftUI
#if os(iOS)
import UserNotifications
#endif

/// Asks for the parental PIN (or a new one) before doing something.
struct PinPrompt: Identifiable {
    enum Mode { case check, create }
    let id = UUID()
    var mode: Mode
    var title: String
    var onSuccess: () -> Void
}

extension Notification.Name {
    static let riggyOpenChannel = Notification.Name("riggyOpenChannel")
}

/// Hidden and locked categories, the parental PIN and programme reminders.
extension AppModel {

    // MARK: categories

    func categoryKey(_ kind: CategoryKind, _ group: String) -> String {
        "\(settings.activePlaylistId)|\(kind.rawValue)|\(group)"
    }

    var hasPin: Bool { !settings.pinHash.isEmpty }

    static func looksAdult(_ group: String) -> Bool {
        group.range(of: "(?i)(adult|xxx|porn|\\b18\\s*\\+|\\+\\s*18\\b)", options: .regularExpression) != nil
    }

    func isHidden(_ kind: CategoryKind, _ group: String) -> Bool { settings.hiddenGroups.contains(categoryKey(kind, group)) }

    /// Locked by the user, or automatically because it looks adult. Only applies once a PIN is set.
    func isLocked(_ kind: CategoryKind, _ group: String) -> Bool {
        guard hasPin else { return false }
        return settings.lockedGroups.contains(categoryKey(kind, group)) || (settings.lockAdult && Self.looksAdult(group))
    }

    func isLockedAutomatically(_ group: String) -> Bool { hasPin && settings.lockAdult && Self.looksAdult(group) }

    private func blocked(_ kind: CategoryKind, _ group: String) -> Bool {
        isHidden(kind, group) || (!parentalUnlocked && isLocked(kind, group))
    }

    func setHidden(_ kind: CategoryKind, _ group: String, _ hidden: Bool) {
        let key = categoryKey(kind, group)
        var list = settings.hiddenGroups.filter { $0 != key }
        if hidden { list.append(key) }
        settings.hiddenGroups = list
        repo.saveSettings(settings)
    }

    func setLocked(_ kind: CategoryKind, _ group: String, _ locked: Bool) {
        let key = categoryKey(kind, group)
        var list = settings.lockedGroups.filter { $0 != key }
        if locked { list.append(key) }
        settings.lockedGroups = list
        repo.saveSettings(settings)
    }

    func setLockAdult(_ v: Bool) { settings.lockAdult = v; repo.saveSettings(settings) }

    func showAllCategories(_ kind: CategoryKind) {
        let prefix = "\(settings.activePlaylistId)|\(kind.rawValue)|"
        settings.hiddenGroups = settings.hiddenGroups.filter { !$0.hasPrefix(prefix) }
        repo.saveSettings(settings)
    }

    /// Every category of a kind in the full catalogue (including hidden and locked ones).
    func allGroups(_ kind: CategoryKind) -> [String] {
        switch kind {
        case .live: return live.value?.groups ?? []
        case .movie: return movies.value?.groups ?? []
        case .series: return series.value?.groups ?? []
        }
    }

    /// Which category each item is in: only needed to keep locked ones out.
    func indexGroups() {
        guard hasPin else { groupIndex = [:]; return }
        var idx: [String: String] = [:]
        for c in live.value?.channels ?? [] { idx[c.ref.key] = c.group }
        for m in movies.value?.movies ?? [] { idx[m.ref.key] = m.group }
        for s in series.value?.series ?? [] { idx[s.ref.key] = s.group }
        groupIndex = idx
    }

    /// A catalogue arrived.
    func changed(_ kind: CategoryKind) {
        if hasPin { indexGroups() }
        refilter(kind)
    }

    func refilter() { CategoryKind.allCases.forEach(refilter) }

    private func refilter(_ kind: CategoryKind) {
        /// Without anything hidden or locked, what's shown is the catalogue itself.
        func pass<L>(_ load: Load<L>, _ groups: KeyPath<L, [String]>, _ without: (L, Set<String>) -> L) -> Load<L> {
            guard case .ready(let lib) = load else { return load }
            let bad = Set(lib[keyPath: groups].filter { blocked(kind, $0) })
            return bad.isEmpty ? load : .ready(without(lib, bad))
        }
        switch kind {
        case .live: liveShown = pass(live, \.groups) { l, bad in LiveLibrary(channels: l.channels.filter { !bad.contains($0.group) }, groups: l.groups.filter { !bad.contains($0) }) }
        case .movie: moviesShown = pass(movies, \.groups) { l, bad in VodLibrary(movies: l.movies.filter { !bad.contains($0.group) }, groups: l.groups.filter { !bad.contains($0) }) }
        case .series: seriesShown = pass(series, \.groups) { l, bad in SeriesLibrary(series: l.series.filter { !bad.contains($0.group) }, groups: l.groups.filter { !bad.contains($0) }) }
        }
        countGroups(kind)
    }

    /// How many items each category has, counted away from the screen.
    private func countGroups(_ kind: CategoryKind) {
        let channels = kind == .live ? liveShown.value?.channels : nil, films = kind == .movie ? moviesShown.value?.movies : nil, shows = kind == .series ? seriesShown.value?.series : nil
        Task { [weak self] in
            let r: [AppSection: [String: Int]] = await Task.detached(priority: .utility) {
                func count<S: Sequence>(_ groups: S) -> [String: Int] where S.Element == String {
                    var n: [String: Int] = [:], all = 0
                    for g in groups { n[g, default: 0] += 1; all += 1 }
                    n[AppModel.all] = all
                    return n
                }
                if let channels {
                    let live = count(channels.lazy.filter { !Names.isHeading($0.name) }.map(\.group))
                    return [.live: live, .guide: live, .catchup: count(channels.lazy.filter(\.hasCatchup).map(\.group))]
                }
                if let films { return [.movies: count(films.lazy.map(\.group))] }
                if let shows { return [.series: count(shows.lazy.map(\.group))] }
                return [:]
            }.value
            if !r.isEmpty { self?.groupCounts.merge(r) { $1 } }
        }
    }

    /// True when the item sits in a locked category and the PIN hasn't been entered.
    func isRestricted(_ ref: MediaRef, parentId: String = "") -> Bool {
        guard hasPin, !parentalUnlocked else { return false }
        let kind: CategoryKind
        let key: String
        switch ref.kind {
        case .live:
            kind = .live; key = ref.key
        case .catchup:
            kind = .live
            key = MediaRef(playlistId: ref.playlistId, kind: .live, id: ref.id.before("|")).key
        case .movie:
            kind = .movie; key = ref.key
        case .series:
            kind = .series; key = ref.key
        case .episode:
            kind = .series; key = parentId
        }
        guard let g = groupIndex[key] else { return false }
        return isLocked(kind, g)
    }

    var visibleHistory: [WatchEntry] { history.filter { !isRestricted($0.ref, parentId: $0.parentId) } }
    var visibleFavourites: [Favourite] { favourites.filter { !isRestricted($0.ref) } }

    // MARK: PIN

    private func pinHashFor(_ pin: String) -> String { stableId("riggy-parental-pin-v1|\(pin)") }

    func checkPin(_ pin: String) -> Bool { hasPin && pinHashFor(pin) == settings.pinHash }

    func setPin(_ pin: String) {
        settings.pinHash = pinHashFor(pin)
        repo.saveSettings(settings)
        indexGroups()
        parentalUnlocked = false
        show("Parental PIN set")
    }

    func removePin() {
        settings.pinHash = ""
        repo.saveSettings(settings)
        show("Parental PIN removed")
    }

    /// Runs `then` straight away when nothing is locked or the PIN was already entered; otherwise asks for it.
    func requestUnlock(_ then: @escaping () -> Void = {}) {
        if !hasPin || parentalUnlocked { then(); return }
        pinPrompt = PinPrompt(mode: .check, title: "Enter your parental PIN") { [weak self] in
            self?.parentalUnlocked = true
            then()
        }
    }

    func askNewPin() {
        pinPrompt = PinPrompt(mode: .create, title: "Choose a 4-digit PIN") {}
    }

    func lockAgain() { if parentalUnlocked { parentalUnlocked = false } }

    // MARK: opening a channel from a reminder

    func openChannel(key: String) {
        pendingChannelKey = key
        openPendingChannel()
    }

    func openPendingChannel() {
        guard let key = pendingChannelKey, let lib = live.value else { return }
        pendingChannelKey = nil
        guard let c = lib.channels.first(where: { key.hasSuffix($0.ref.id) && $0.id == key }) else {
            show("That channel isn't in the playlist you're using now.", error: true)
            return
        }
        let context = (liveShown.value?.channels ?? []).filter { $0.group == c.group }
        playChannel(c, context: context.isEmpty ? [c] : context)
    }

    // MARK: reminders

    func reminderId(_ ch: Channel, _ p: Programme) -> String { "remind|\(ch.id)|\(p.start)" }
    func hasReminder(_ ch: Channel, _ p: Programme) -> Bool { reminders.contains(reminderId(ch, p)) }

    #if os(iOS)
    func toggleReminder(_ ch: Channel, _ p: Programme) {
        let id = reminderId(ch, p)
        let center = UNUserNotificationCenter.current()
        if reminders.contains(id) {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            reminders.remove(id)
            show("Reminder removed")
            return
        }
        let title = p.title
        let body = "Starts at \(Fmt.clock(p.start, use24h: settings.use24h)) on \(ch.name). Tap to watch."
        let fireIn = max(5, Double(p.start - 5 * 60_000 - nowMs()) / 1000)
        Task {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else {
                show("Allow notifications for RiggyIPTV in the iPhone Settings app to get reminders.", error: true)
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.userInfo = ["channel": ch.id]
            let req = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: fireIn, repeats: false))
            do {
                try await center.add(req)
                reminders.insert(id)
                show("We'll remind you 5 minutes before “\(title)” starts")
            } catch {
                show("The reminder couldn't be set.", error: true)
            }
        }
    }

    func refreshReminders() {
        Task {
            let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
            reminders = Set(pending.map(\.identifier).filter { $0.hasPrefix("remind|") })
        }
    }
    #else
    func toggleReminder(_ ch: Channel, _ p: Programme) {}
    func refreshReminders() {}
    #endif
}
