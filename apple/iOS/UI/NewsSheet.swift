import SwiftUI

/// What's new, shown once after an update to those who used the app before. A touch goes straight to it.
struct NewsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.verticalSizeClass) private var height
    let done: () -> Void
    @State private var there = 0

    private struct Item { var icon: String, title: String, text: String, go: (() -> Void)? = nil }
    private var items: [Item] {
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone", name = model.favouriteChannels.first.map { model.shownName($0) } ?? "BBC One"
        var all = [Item(icon: "airplayvideo", title: "It fills your TV", text: "Mirror your screen, and what you watch fills the TV. Your \(device) is the remote.", go: { model.tvHelp = true })]
        if model.lands != nil || model.manyLands != nil { all.append(Item(icon: "globe", title: "Only your countries", text: "Pick the ones you watch, and the lists get short.", go: { model.choosingLands = true })) }
        all.append(Item(icon: "speedometer", title: "Why does it stop?", text: "The app finds out whether it's your internet or your provider.", go: { model.checking = true }))
        if model.settings.layout == .modern { all.append(Item(icon: "moon.stars", title: "Tonight", text: "What's coming up on your channels, further down on Home.")) }
        all += [
            Item(icon: device == "iPad" ? "iphone" : "ipad", title: "Go on somewhere else", text: "Your playlists are offered on your \(device == "iPad" ? "iPhone" : "iPad") too, and a film goes on there where you stopped."),
            Item(icon: "arrow.down.to.line", title: "Keep more, and see how big it is", text: "Programmes from catch-up can be downloaded too."),
            Item(icon: "waveform", title: "Ask Siri", text: "“Watch \(name) on Riggy.”"),
        ]
        // Five are read, more aren't.
        return Array(all.prefix(5))
    }

    var body: some View {
        let low = height == .compact
        ScrollView {
            VStack(spacing: 0) {
                if !low {
                    LivingPicture(name: "tv").frame(width: 260, height: 196)
                        .mask(RadialGradient(stops: [.init(color: .black, location: 0.35), .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: 128))
                        .padding(.top, 20).accessibilityHidden(true)
                }
                Text("New in RiggyIPTV").font(.wide(25, .bold)).foregroundStyle(Theme.metalText).padding(.top, low ? 24 : 2).padding(.bottom, 18).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    let all = items
                    ForEach(all.indices, id: \.self) { i in
                        row(all[i])
                            .opacity(there > i ? 1 : 0).offset(y: there > i ? 0 : 14)
                        if i + 1 < all.count { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 69).opacity(there > i ? 1 : 0) }
                    }
                }
                .lacquer(22)
            }
            .padding(.horizontal, 18).padding(.bottom, 20)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            BigButton(icon: "checkmark", title: "Continue") { done() }.frame(maxWidth: 420).padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [.clear, Theme.bgDeep.opacity(0.92)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45)).ignoresSafeArea())
        }
        .sheetLook([.large])
        .task {
            // One after the other, as they're read.
            if UIAccessibility.isReduceMotionEnabled { there = 9; return }
            for i in 1...8 { try? await Task.sleep(nanoseconds: i == 1 ? 280_000_000 : 75_000_000); withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { there = i } }
        }
    }

    @ViewBuilder private func row(_ i: Item) -> some View {
        let face = HStack(spacing: 14) {
            IconPlate(icon: i.icon, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(i.title).font(.system(size: 16.5, weight: .semibold)).foregroundColor(.white)
                Text(i.text).font(.system(size: 14)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if i.go != nil { Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.dim) }
        }
        .padding(.horizontal, 15).padding(.vertical, 12).frame(minHeight: 64).contentShape(Rectangle())
        if let go = i.go {
            // (That's a page of its own: this one has to be gone first.)
            Button { Knock.light(); done(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { go() } } label: { face }.buttonStyle(RowPress())
        } else { face.accessibilityElement(children: .combine) }
    }
}

struct News: ViewModifier {
    @EnvironmentObject var model: AppModel
    @AppStorage("news") private var seen = ""
    @State private var shows = false
    private static let version = "2.3"
    func body(content: Content) -> some View {
        content
            .task(id: "\(model.opening == nil)|\(model.player == nil)|\(model.playlists.isEmpty)") {
                #if DEBUG
                if DemoMode.active { return }
                #endif
                guard seen != Self.version, model.opening == nil else { return }
                // Whoever has just installed it has everything to discover.
                if model.playlists.isEmpty { seen = Self.version; return }
                guard model.player == nil, SceneDelegate.waiting == nil else { return }
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                guard !Task.isCancelled, model.player == nil, model.visiting == nil, model.pinPrompt == nil, !model.checking, !model.choosingLands else { return }
                shows = true
            }
            .sheet(isPresented: $shows, onDismiss: { seen = Self.version }) { NewsSheet { shows = false }.environmentObject(model) }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { n in if n.object as? String == "news" { shows = true } else if n.object as? String == "nonews" { shows = false } }
            #endif
    }
}
