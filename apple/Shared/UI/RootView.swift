import SwiftUI
#if os(iOS)
import AVFoundation
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Channel to open after a reminder was tapped (the app may still be starting).
    static var pendingChannelKey: String?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = DownloadManager.shared   // reconnect to downloads that ran while the app was closed
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let key = response.notification.request.content.userInfo["channel"] as? String {
            AppDelegate.pendingChannelKey = key
            DispatchQueue.main.async { NotificationCenter.default.post(name: .riggyOpenChannel, object: nil) }
        }
        completionHandler()
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        DownloadManager.shared.backgroundCompletion = completionHandler
    }
}
#endif

@main
struct RiggyApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    init() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        #endif
        // Logos and posters are kept, so lists don't flicker or load again.
        URLCache.shared = URLCache(memoryCapacity: 64 << 20, diskCapacity: 400 << 20)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Theme.accentBright)
        }
        .onChange(of: phase) { p in
            if p == .active { model.refreshVpn(); model.refreshReminders() }
            // Locked categories lock again when the app is left (but not while something is playing in picture in picture).
            if p == .background && model.player == nil { model.lockAgain() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var showIntro = true

    var body: some View {
        ZStack(alignment: .bottom) {
            #if os(tvOS)
            TvShell()
            #else
            PhoneShell()
            // The player lives over the app rather than in its own screen, so it can shrink to a small
            // window and keep playing while you look around.
            if let req = model.player {
                PlayerView(request: req, model: model) { withAnimation(.easeOut(duration: 0.25)) { model.closePlayer() } }
                    .id(req.id)
                    .transition(.move(edge: .bottom))
                    .zIndex(8)
            }
            #endif
            ToastView().zIndex(9)
            #if os(iOS)
            if showIntro {
                SplashView { showIntro = false }
                    .transition(.opacity)
                    .zIndex(10)
            }
            #endif
        }
        .screenBackground()
        #if os(tvOS)
        .fullScreenCover(item: $model.player) { req in
            PlayerView(request: req, model: model) { model.closePlayer() }
                .environmentObject(model)
        }
        #endif
        .sheet(item: $model.pinPrompt) { prompt in
            PinSheet(prompt: prompt).environmentObject(model)
        }
        #if DEBUG
        .modifier(DemoScreenRunner())
        .onAppear { if DemoMode.active { showIntro = false } }
        #endif
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: .riggyOpenChannel)) { _ in openReminderChannel() }
        .onAppear { openReminderChannel() }
        #endif
    }

    #if os(iOS)
    private func openReminderChannel() {
        guard let key = AppDelegate.pendingChannelKey else { return }
        AppDelegate.pendingChannelKey = nil
        model.openChannel(key: key)
    }
    #endif
}

struct ToastView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let t = model.toast {
            Text(t.text)
                .font(Theme.body).foregroundColor(.white).multilineTextAlignment(.center)
                .padding(.horizontal, 22).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(t.isError ? Theme.hex(0x3A2A0A) : Theme.hex(0x2B1A1D)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(t.isError ? Theme.amber : Theme.accentBright, lineWidth: 1))
                .padding(.bottom, Theme.tv ? 50 : 90)
                .padding(.horizontal)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: t.id) {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    if model.toast?.id == t.id { withAnimation { model.toast = nil } }
                }
                .allowsHitTesting(false)
        }
    }
}

/// The screen for a section, used by both the Apple TV rail and the iPhone tabs.
struct SectionScreen: View {
    let section: AppSection
    var body: some View {
        switch section {
        case .home: HomeView()
        case .live: LiveView()
        case .guide: GuideView()
        case .catchup: CatchupChannelsView()
        case .movies: MoviesView()
        case .series: SeriesListView()
        case .search: SearchView()
        case .favourites: FavouritesView()
        case .recent: RecentView()
        case .downloads: DownloadsView()
        case .playlists: PlaylistsView()
        case .vpn: VpnView()
        case .settings: SettingsView()
        }
    }
}

struct HeaderBar: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: Theme.gap) {
            if let p = model.activePlaylist {
                Label(p.name, systemImage: "list.bullet.rectangle").font(Theme.small).foregroundColor(Theme.muted).lineLimit(1)
            }
            Spacer()
            VpnPill()
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Text(Fmt.clock(nowMs(), use24h: model.settings.use24h)).font(Theme.bodyBold).foregroundColor(.white)
            }
        }
    }
}

struct VpnPill: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let color: Color = model.vpn == .active ? Theme.green : model.vpn == .none ? Theme.amber : Theme.dim
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: Theme.tv ? 14 : 8, height: Theme.tv ? 14 : 8)
            Text(model.vpn.label).font(Theme.tiny).foregroundColor(.white)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(Theme.panel2))
        .overlay(Capsule().stroke(color.opacity(0.6), lineWidth: 1))
    }
}

#if os(tvOS)
/// Apple TV: left navigation rail like the Fire TV app, content on the right.
struct TvShell: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 14) {
                        Image("logo").resizable().scaledToFit().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 14))
                        Text("RiggyIPTV").font(.system(size: 34, weight: .heavy)).foregroundColor(.white)
                    }
                    .padding(.bottom, 24)
                    ForEach(AppSection.allCases.filter { $0 != .downloads }) { s in
                        Button { model.section = s } label: {
                            Label(s.title, systemImage: s.icon).font(.system(size: 26, weight: .semibold)).lineLimit(1)
                        }
                        .buttonStyle(RowButtonStyle(selected: model.section == s))
                    }
                }
                .padding(.vertical, 50)
                .padding(.horizontal, 24)
            }
            .frame(width: 400)
            .background(Theme.rail.opacity(0.85).ignoresSafeArea())

            VStack(spacing: 0) {
                HeaderBar().padding(.horizontal, Theme.pad).padding(.top, 36).padding(.bottom, 8)
                NavigationStack {
                    SectionScreen(section: model.section)
                        .toolbar(.hidden, for: .navigationBar)
                }
                .id(model.section)
            }
        }
        .ignoresSafeArea(edges: .horizontal)
    }
}
#else
/// iPhone / iPad: tabs at the bottom; less-used sections live under More.
struct PhoneShell: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: AppSection = .home
    @State private var morePath: [AppSection] = []
    /// Compact when an iPhone is on its side: small titles leave more room for the screen itself.
    @Environment(\.verticalSizeClass) private var verticalSize
    private static let tabs: [AppSection] = [.home, .live, .movies, .series]

    var body: some View {
        TabView(selection: $tab) {
            ForEach(Self.tabs) { s in
                NavigationStack {
                    SectionScreen(section: s)
                        .navigationTitle(s.title)
                        .navigationBarTitleDisplayMode(verticalSize == .compact ? .inline : .large)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                if s != .home { Button { model.section = .search } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel("Search") }
                            }
                        }
                        // Home fills the whole screen itself (banner, tiles, quick access), so it has no title bar.
                        .toolbar(s == .home ? .hidden : .automatic, for: .navigationBar)
                        .screenBackground()
                }
                .tabItem { Label(s.title, systemImage: s.icon) }
                .tag(s)
            }
            NavigationStack(path: $morePath) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(AppSection.allCases.filter { !Self.tabs.contains($0) }) { s in
                            NavigationLink(value: s) {
                                HStack(spacing: 12) {
                                    Image(systemName: s.icon).font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                                        .frame(width: 42, height: 42)
                                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.sectionGradient(s)))
                                    Text(s == .recent ? "Watched" : s.title).font(Theme.bodyBold).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                                    Spacer(minLength: 0)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panel))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
                            }
                            .buttonStyle(CardButtonStyle())
                        }
                    }
                    .padding(Theme.pad)
                }
                .screenBackground()
                .navigationTitle("More")
                .navigationDestination(for: AppSection.self) { s in
                    SectionScreen(section: s).navigationTitle(s.title).screenBackground()
                }
            }
            .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }
            .tag(AppSection.settings)
        }
        .onAppear { route(model.section) }
        .onChange(of: model.section) { route($0) }
        .onChange(of: tab) { t in if Self.tabs.contains(t) && model.section != t { model.section = t } }
        .onChange(of: morePath) { p in if let last = p.last, model.section != last { model.section = last } }
    }

    private func route(_ s: AppSection) {
        if Self.tabs.contains(s) {
            tab = s
        } else {
            tab = .settings
            morePath = [s]
        }
    }
}
#endif
