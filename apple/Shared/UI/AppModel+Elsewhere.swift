import SwiftUI
#if os(iOS)
import UIKit

/// The person's other devices: what's on them is offered here, and what's here is offered there (see Elsewhere).
extension AppModel {
    /// This device's own name among them. An app that's installed again has a new one: what was on it before is then offered too.
    private static let me: String = { String((UIDevice.current.identifierForVendor?.uuidString ?? "here").prefix(8)) }()
    static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    /// Looks what's there, and says what's here. The keychain is asked away from the screen.
    func meetOthers(after wait: Double = 0.6) {
        othersTask?.cancel()
        guard settings.withOthers, !comesLater else { if !offers.isEmpty { offers = [] }; return }
        othersTask = Task { [weak self] in
            // Several things often change at once.
            try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            guard let self, !Task.isCancelled else { return }
            // What's in a locked category isn't told to anybody.
            let here = self.playlists, not = Set(self.settings.offersNot), mine = here.compactMap { Offer($0, favourites: self.favourites(in: $0).filter { !self.isUnderLock($0) }, by: Self.me, on: Self.device) }
            let history = self.history, open = history.filter { !self.isUnderLock($0.ref, parentId: $0.parentId, known: $0.locked) }, since = self.settings.historyCleared, without = self.settings.historyWithout
            let found = await Task.detached(priority: .utility) { () -> (offers: [Offer], further: [WatchEntry])? in
                guard let there = PlaylistCloud.all() else { return nil }
                Elsewhere.news(mine, there: there, me: Self.me).forEach(PlaylistCloud.put)
                let all = PlaylistCloud.midway(), now = Elsewhere.midway(open, here, by: Self.me, now: nowMs())
                if now != all.first(where: { $0.by == Self.me }) ?? Midway(by: Self.me, all: []) { PlaylistCloud.put(now) }
                return (Elsewhere.offers(there, here: here, me: Self.me, not: not), Elsewhere.further(all, me: Self.me, history: history, playlists: here, since: since, without: without))
            }.value
            guard let found, !Task.isCancelled else { return }
            if found.offers != self.offers { withAnimation(.easeOut(duration: 0.3)) { self.offers = found.offers } }
            self.goOn(found.further)
        }
    }

    /// What was gone on with somewhere else goes on from there here too.
    private func goOn(_ further: [WatchEntry]) {
        let new = further.filter { $0.ref.key != nowPlayingKey || player == nil }
        guard !new.isEmpty else { return }
        var h = history
        for e in new { h.removeAll { $0.id == e.id }; h.append(e) }
        h.sort { $0.updatedAt > $1.updatedAt }
        withAnimation(.easeOut(duration: 0.25)) { history = Following.trimmed(h); markLocked() }
        repo.saveHistory(history)
        for e in new where e.progress >= Following.end { follows(e) }
    }

    /// One touch, and it's here too.
    func take(_ o: Offer) async {
        guard let r = o.playlist, taking == nil else { return }
        taking = o.id
        await importFromPhone(r, from: "your \(o.on)")
        taking = nil
        meetOthers()
    }

    /// It isn't offered on this device any more.
    func wave(_ o: Offer) {
        guard let r = o.playlist else { return }
        settings.offersNot.append(Elsewhere.key(r)); repo.saveSettings(settings)
        withAnimation(.easeOut(duration: 0.25)) { offers.removeAll { $0.id == o.id } }
    }

    /// Somebody deleted it here: it isn't offered anywhere any more, nor here again.
    func unsay(_ p: Playlist) {
        guard p.type != .m3uFile else { return }
        let k = Elsewhere.key(p)
        if !settings.offersNot.contains(k) { settings.offersNot.append(k); repo.saveSettings(settings) }
        Task.detached(priority: .utility) { Elsewhere.about(k, PlaylistCloud.all() ?? []).forEach(PlaylistCloud.drop) }
    }

    func setWithOthers(_ on: Bool) {
        settings.withOthers = on; repo.saveSettings(settings)
        if on { meetOthers() } else { offers = []; unsayAll() }
    }
    /// What this device has said is taken back.
    func unsayAll() {
        othersTask?.cancel()
        Task.detached(priority: .utility) { (PlaylistCloud.all() ?? []).filter { $0.by == Self.me }.forEach(PlaylistCloud.drop); PlaylistCloud.put(Midway(by: Self.me, all: [])) }
    }

    #if DEBUG
    /// As if somebody had an iPad with a playlist on it.
    func pretendOther(_ p: Playlist?, favourites f: [Favourite] = []) {
        for o in PlaylistCloud.all() ?? [] where o.by == "test" { PlaylistCloud.drop(o) }
        PlaylistCloud.put(Midway(by: "test", all: []))
        if let p, let o = Offer(p, favourites: f, by: "test", on: "iPad") { PlaylistCloud.put(o) }
    }
    /// … on which something was watched just now.
    func pretendOther(watched e: WatchEntry, of p: Playlist) { var x = e; x.updatedAt = nowMs(); PlaylistCloud.put(Elsewhere.midway([x], [p], by: "test", now: nowMs())) }
    static var myName: String { me }
    #endif
}

/// What's on somebody's other devices and not here yet.
struct OffersNote: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ForEach(model.offers) { o in
            if let r = o.playlist {
                let n = r.favourites.values.reduce(0) { $0 + $1.count }, name = r.name.isBlank ? "this playlist" : r.name, busy = model.taking == o.id
                VStack(alignment: .leading, spacing: 13) {
                    HStack(alignment: .top, spacing: 14) {
                        IconPlate(icon: o.on == "iPad" ? "ipad" : "iphone", size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Use \(name) here too?").font(.system(size: 16.5, weight: .semibold)).foregroundColor(.white)
                            // (It may have been on this very phone, before the app was deleted.)
                            Text("It's from your \(o.on)\(n == 0 ? "" : ", with your \(n == 1 ? "favourite" : "\(n) favourites")"). There's nothing to type.").font(.system(size: 14)).foregroundColor(Theme.muted).lineSpacing(2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 10) {
                        if busy { HStack(spacing: 10) { ProgressView().tint(.white); Text("Getting it…").font(.system(size: 15, weight: .medium)).foregroundColor(.white) }.frame(minHeight: 42) }
                        else {
                            Button("Use it here") { Knock.light(); Task { await model.take(o) } }.buttonStyle(PillButtonStyle(primary: true))
                            Button("Not here") { Knock.light(); model.wave(o) }.buttonStyle(PillButtonStyle())
                        }
                    }
                    .padding(.leading, 54)
                }
                .padding(15).frame(maxWidth: .infinity, alignment: .leading).lacquer(20)
                .transition(.opacity)
            }
        }
    }
}
#else
extension AppModel {
    func meetOthers(after wait: Double = 0) {}
    func unsay(_ p: Playlist) {}
    func unsayAll() {}
}
#endif
