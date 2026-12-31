import SwiftUI
#if os(iOS)
import UIKit

/// The person's other devices: what's on them is offered here, and what's here is offered there (see Elsewhere).
extension AppModel {
    /// This device's own name among them. An app that's installed again has a new one: what was on it before is then offered too.
    private static let me: String = { String((UIDevice.current.identifierForVendor?.uuidString ?? "here").prefix(8)) }()
    static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    /// Looks what's there, and says what's here. The keychain is asked away from the screen.
    func meetOthers() {
        othersTask?.cancel()
        guard settings.withOthers, !comesLater else { if !offers.isEmpty { offers = [] }; return }
        let here = playlists, not = Set(settings.offersNot), mine = here.compactMap { Offer($0, favourites: favourites(in: $0), by: Self.me, on: Self.device) }
        othersTask = Task { [weak self] in
            // Several things often change at once.
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .utility) { () -> [Offer]? in
                guard let there = PlaylistCloud.all() else { return nil }
                Elsewhere.news(mine, there: there, me: Self.me).forEach(PlaylistCloud.put)
                return Elsewhere.offers(there, here: here, me: Self.me, not: not)
            }.value
            guard let self, let found, !Task.isCancelled, found != self.offers else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.offers = found }
        }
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
        Task.detached(priority: .utility) { (PlaylistCloud.all() ?? []).filter { $0.by == Self.me }.forEach(PlaylistCloud.drop) }
    }

    #if DEBUG
    /// As if somebody had an iPad with a playlist on it.
    func pretendOther(_ p: Playlist?, favourites f: [Favourite] = []) {
        for o in PlaylistCloud.all() ?? [] where o.by == "test" { PlaylistCloud.drop(o) }
        if let p, let o = Offer(p, favourites: f, by: "test", on: "iPad") { PlaylistCloud.put(o) }
    }
    static var myName: String { me }
    #endif
}

/// What's on somebody's other devices and not here yet.
struct OffersNote: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ForEach(model.offers) { o in
            if let r = o.playlist {
                let n = r.favourites.values.reduce(0) { $0 + $1.count }, name = r.name.isBlank ? "A playlist" : r.name, busy = model.taking == o.id
                VStack(alignment: .leading, spacing: 13) {
                    HStack(alignment: .top, spacing: 14) {
                        IconPlate(icon: o.on == "iPad" ? "ipad" : "iphone", size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(name) is on your \(o.on)").font(.system(size: 16.5, weight: .semibold)).foregroundColor(.white)
                            Text(n == 0 ? "Use it here too. There's nothing to type." : "Use it here too, with your \(n == 1 ? "favourite" : "\(n) favourites"). There's nothing to type.").font(.system(size: 14)).foregroundColor(Theme.muted).lineSpacing(2)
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
    func meetOthers() {}
    func unsay(_ p: Playlist) {}
    func unsayAll() {}
}
#endif
