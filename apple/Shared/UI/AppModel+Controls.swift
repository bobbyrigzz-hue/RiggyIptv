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

    static func looksAdult(_ group: String) -> Bool { Names.isForAdults(group) }

    func isHidden(_ kind: CategoryKind, _ group: String) -> Bool { !settings.hiddenGroups.isEmpty && settings.hiddenGroups.contains(categoryKey(kind, group)) }

    /// Locked by the user, or automatically because it looks adult. Only applies once a PIN is set.
    func isLocked(_ kind: CategoryKind, _ group: String) -> Bool {
        guard hasPin else { return false }
        return settings.lockedGroups.contains(categoryKey(kind, group)) || (settings.lockAdult && Self.looksAdult(group))
    }

    func isLockedAutomatically(_ group: String) -> Bool { hasPin && settings.lockAdult && Self.looksAdult(group) }

    func setHidden(_ kind: CategoryKind, _ group: String, _ hidden: Bool) { setHidden(kind, [group], hidden) }
    func setHidden(_ kind: CategoryKind, _ groups: [String], _ hidden: Bool) {
        let keys = groups.map { categoryKey(kind, $0) }, these = Set(keys)
        var list = settings.hiddenGroups.filter { !these.contains($0) }
        if hidden { list += keys }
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

    /// Goes through the lists for what's in a locked category, so that nothing has to be asked for its categories later.
    func findLocked(_ kinds: [CategoryKind] = CategoryKind.allCases) {
        guard hasPin else { if !lockedItems.isEmpty { lockedItems = [:] }; return }
        for kind in kinds {
            let locks = Sieve(prefix: categoryKey(kind, ""), locked: Set(settings.lockedGroups), locks: true, adult: settings.lockAdult, kind: kind)
            func keys<S: Shelved>(_ all: [S]?, _ groups: [String]?) -> Set<String>? {
                guard let all, let groups else { return nil }
                let under = locks.parts(groups).locked
                return under.isEmpty ? [] : Set(all.lazy.filter { under.contains($0.group) || !$0.also.isEmpty && $0.also.contains(where: under.contains) }.map(\.ref.key))
            }
            switch kind {
            case .live: lockedItems[kind] = keys(live.value?.channels, live.value?.groups)
            case .movie: lockedItems[kind] = keys(movies.value?.movies, movies.value?.groups)
            case .series: lockedItems[kind] = keys(series.value?.series, series.value?.groups)
            }
        }
        markLocked()
    }

    /// What was watched remembers that it's locked, for when its list isn't there: before it has come, or when another playlist is open.
    func markLocked() {
        guard hasPin else { return }
        var h = history
        for i in h.indices { h[i].locked = isUnderLock(h[i].ref, parentId: h[i].parentId, known: h[i].locked) ? true : nil }
        if h != history { history = h; repo.saveHistory(h) }
    }

    /// A catalogue arrived.
    func changed(_ kind: CategoryKind) {
        if hasPin { findLocked([kind]) }
        refilter(kind)
    }

    func refilter() { CategoryKind.allCases.forEach(refilter) }

    /// What isn't shown of a kind.
    func sieve(_ kind: CategoryKind) -> Sieve {
        let chosen = lands
        return Sieve(prefix: categoryKey(kind, ""), hidden: Set(settings.hiddenGroups), locked: Set(settings.lockedGroups), locks: hasPin && !parentalUnlocked, adult: settings.lockAdult,
                     lands: chosen.map(Lands.Choice.init), kind: kind)
    }

    private func refilter(_ kind: CategoryKind) {
        switch kind {
        case .live: sift(kind, live, \.liveShown, live.value?.channels.count ?? 0, live.value?.groups ?? []) { l, g, h, k in LiveLibrary(channels: l.channels.compactMap { $0.without(h, k) }, groups: g) }
        case .movie: sift(kind, movies, \.moviesShown, movies.value?.movies.count ?? 0, movies.value?.groups ?? []) { l, g, h, k in VodLibrary(movies: l.movies.compactMap { $0.without(h, k) }, groups: g) }
        case .series: sift(kind, series, \.seriesShown, series.value?.series.count ?? 0, series.value?.groups ?? []) { l, g, h, k in SeriesLibrary(series: l.series.compactMap { $0.without(h, k) }, groups: g) }
        }
    }

    /// Without anything hidden or locked, what's shown is the catalogue itself.
    private func sift<L>(_ kind: CategoryKind, _ load: Load<L>, _ shown: ReferenceWritableKeyPath<AppModel, Load<L>>, _ count: Int, _ groups: [String], _ without: @escaping @Sendable (L, [String], Set<String>, Set<String>) -> L) {
        sifting[kind]?.cancel(); sifting[kind] = nil
        let sieve = sieve(kind)
        guard case .ready(let lib) = load, !sieve.isOpen else { self[keyPath: shown] = load; return countGroups(kind) }
        @Sendable func through() -> L {
            let (h, k) = sieve.parts(groups)
            return h.isEmpty && k.isEmpty ? lib : without(lib, groups.filter { !h.contains($0) && !k.contains($0) }, h, k)
        }
        // A long list is gone through away from the screen. Not when something on it was just locked: that has to be gone at once.
        if count < 4_000 || sieve.locks && self[keyPath: shown].value != nil { self[keyPath: shown] = .ready(through()); return countGroups(kind) }
        sifting[kind] = Task { [weak self] in
            let new = await Task.detached(priority: .userInitiated) { through() }.value
            guard let self, !Task.isCancelled else { return }
            self.sifting[kind] = nil
            self[keyPath: shown] = .ready(new)
            self.countGroups(kind)
        }
    }

    /// How many items each category has, counted away from the screen.
    private func countGroups(_ kind: CategoryKind) {
        let channels = kind == .live ? liveShown.value?.channels : nil, films = kind == .movie ? moviesShown.value?.movies : nil, shows = kind == .series ? seriesShown.value?.series : nil
        Task { [weak self] in
            let r: [AppSection: [String: Int]] = await Task.detached(priority: .utility) {
                func count<S: Sequence>(_ things: S) -> [String: Int] where S.Element: Shelved {
                    var n: [String: Int] = [:], all = 0
                    for x in things { n[x.group, default: 0] += 1; for g in x.also { n[g, default: 0] += 1 }; all += 1 }
                    n[AppModel.all] = all
                    return n
                }
                if let channels {
                    let live = count(channels.lazy.filter { !Names.isHeading($0.name) })
                    return [.live: live, .guide: live, .catchup: count(channels.lazy.filter(\.hasCatchup))]
                }
                if let films { return [.movies: count(films)] }
                if let shows { return [.series: count(shows)] }
                return [:]
            }.value
            if !r.isEmpty { self?.groupCounts.merge(r) { $1 } }
        }
    }

    /// The item sits in a locked category, whether or not the PIN was entered. `known`: what's to be thought when its list isn't there.
    func isUnderLock(_ ref: MediaRef, parentId: String = "", known: @autoclosure () -> Bool? = nil) -> Bool {
        guard hasPin else { return false }
        let kind: CategoryKind = ref.kind == .live || ref.kind == .catchup ? .live : ref.kind == .movie ? .movie : .series
        guard ref.playlistId == settings.activePlaylistId, let under = lockedItems[kind] else { return known() ?? false }
        if under.isEmpty { return false }
        switch ref.kind {
        case .live, .movie, .series: return under.contains(ref.key)
        case .catchup: return under.contains(MediaRef(playlistId: ref.playlistId, kind: .live, id: ref.id.before("|")).key)
        case .episode: return under.contains(parentId)
        }
    }
    /// The same of a favourite, which knows its category.
    func isUnderLock(_ f: Favourite) -> Bool {
        isUnderLock(f.ref, known: { let kind: CategoryKind = f.ref.kind == .live ? .live : f.ref.kind == .movie ? .movie : .series
            return settings.lockedGroups.contains("\(f.ref.playlistId)|\(kind.rawValue)|\(f.group)") || settings.lockAdult && Self.looksAdult(f.group) }())
    }

    /// True when the item sits in a locked category and the PIN hasn't been entered.
    func isRestricted(_ ref: MediaRef, parentId: String = "", known: @autoclosure () -> Bool? = nil) -> Bool { hasPin && !parentalUnlocked && isUnderLock(ref, parentId: parentId, known: known()) }

    var visibleHistory: [WatchEntry] { hasPin && !parentalUnlocked ? history.filter { !isUnderLock($0.ref, parentId: $0.parentId, known: $0.locked) } : history }
    var visibleFavourites: [Favourite] { hasPin && !parentalUnlocked ? favourites.filter { !isUnderLock($0) } : favourites }

    // MARK: PIN

    private func pinHashFor(_ pin: String) -> String { stableId("riggy-parental-pin-v1|\(pin)") }

    func checkPin(_ pin: String) -> Bool { hasPin && pinHashFor(pin) == settings.pinHash }

    func setPin(_ pin: String) {
        settings.pinHash = pinHashFor(pin)
        repo.saveSettings(settings)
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

    /// Where the provider has given it another number, it's found by its name.
    func openChannel(key: String, name: String = "") {
        pendingChannelKey = key; pendingChannelName = name
        openPendingChannel()
    }

    func openPendingChannel() {
        guard let key = pendingChannelKey, let lib = live.value, liveShown.value != nil else { return }
        pendingChannelKey = nil
        guard let c = lib.channels.first(where: { key.hasSuffix($0.ref.id) && $0.id == key }) ?? (pendingChannelName.isEmpty ? nil : lib.channels.first { shownName($0) == pendingChannelName }) else {
            show("That channel isn't in the playlist you're using now.", error: true)
            return
        }
        let context = (liveShown.value?.channels ?? []).filter { $0.isIn(c.group) }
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

    /// The guide was moved: what was asked for goes along, or falls away when that would be over already.
    func moveReminders(_ p: Playlist, minutes: Int) {
        let mine = "remind|\(p.id)|"
        guard reminders.contains(where: { $0.hasPrefix(mine) }) else { return }
        let use24h = settings.use24h
        Task {
            let center = UNUserNotificationCenter.current()
            for r in await center.pendingNotificationRequests() where r.identifier.hasPrefix(mine) {
                guard let start = r.identifier.components(separatedBy: "|").last?.whole, let c = r.content.mutableCopy() as? UNMutableNotificationContent else { continue }
                let to = start + minutes * 60_000, name = c.body.components(separatedBy: " on ").dropFirst().joined(separator: " on ")
                center.removePendingNotificationRequests(withIdentifiers: [r.identifier])
                guard to > nowMs() else { continue }
                c.body = "Starts at \(Fmt.clock(to, use24h: use24h)) on \(name)"
                let id = r.identifier.components(separatedBy: "|").dropLast().joined(separator: "|") + "|\(to)"
                try? await center.add(UNNotificationRequest(identifier: id, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(5, Double(to - 5 * 60_000 - nowMs()) / 1000), repeats: false)))
            }
            refreshReminders()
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
    func moveReminders(_ p: Playlist, minutes: Int) {}
    func refreshReminders() {}
    #endif
}
