import SwiftUI
#if os(iOS)
import AVFoundation
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Channel to open after a reminder was tapped (the app may still be starting).
    static var pendingChannelKey: String?
    /// A message about finished downloads was tapped.
    static var pendingDownloads = false

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Continued.shared.register()
        _ = DownloadManager.shared   // reconnect to downloads that ran while the app was closed
        UNUserNotificationCenter.current().delegate = self
        // Before iOS 26 what can be chosen in a question is blue, whatever the app's colour is.
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor(Theme.accentBright)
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
        } else if response.notification.request.content.userInfo["page"] as? String == "downloads" {
            AppDelegate.pendingDownloads = true
            DispatchQueue.main.async { NotificationCenter.default.post(name: .riggyOpenChannel, object: nil) }
        }
        completionHandler()
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let i = options.shortcutItem { SceneDelegate.waiting = i.type }
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = session.role == .windowExternalDisplayNonInteractive ? TvSceneDelegate.self : SceneDelegate.self
        #if DEBUG
        // As it was before 2.3, to see what that did.
        if DemoMode.args.contains("-asBefore") { c.delegateClass = SceneDelegate.self }
        #endif
        return c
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
        #if DEBUG
        if let how = DemoMode.value("-nextPhone") { SecureStore.pretendNext(late: how == "late") }
        #endif
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        #endif
        #if os(iOS)
        Aftermath.shared.start()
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
            if p == .active { model.bringBack(); model.refreshVpn(); model.refreshReminders(); model.freshen() }
            // Coming, what's on the other devices; going, what's been made a favourite here.
            if p != .inactive { model.meetOthers(after: p == .active ? 0.6 : 0) }
            #if os(iOS)
            if p == .active { model.clearWatched() }
            #endif
            // Locked categories lock again when the app is left (but not while something is playing in picture in picture).
            if p == .background && model.player == nil { model.lockAgain() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            #if os(tvOS)
            TvShell()
            #else
            switch model.settings.layout {
            case .modern: PhoneShell()
            case .classic: ClassicShell()
            case .list: ListShell()
            }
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
            if let o = model.opening {
                OpeningView(opening: o).id(ObjectIdentifier(o)).zIndex(10)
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
        #endif
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: .riggyOpenChannel)) { _ in openReminderChannel() }
        .onAppear { openReminderChannel() }
        .modifier(Shortcuts())
        .modifier(Asked())
        .modifier(News())
        .modifier(Stars())
        .background { AppKeys() }
        .onAppear { DispatchQueue.main.async { Television.shared.meet(model) } }
        .onOpenURL { model.opened($0) }
        .sheet(item: $model.sending) { SendSheet(tv: $0.tv).environmentObject(model) }
        .sheet(isPresented: $model.sorting) { SortSheet().environmentObject(model) }
        .sheet(isPresented: $model.choosingLands) { LandsSheet().environmentObject(model) }
        .sheet(isPresented: $model.checking) { CheckupSheet().environmentObject(model) }
        .sheet(isPresented: $model.tvHelp) { TvHelp().environmentObject(model) }
        .onChange(of: model.player != nil && !model.playerMini) { LivingPictureView.covered = $0 }
        #endif
    }

    #if os(iOS)
    private func openReminderChannel() {
        if AppDelegate.pendingDownloads { AppDelegate.pendingDownloads = false; model.section = .downloads }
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
            words(t)
                .padding(.bottom, Theme.tv ? 50 : 24)
                .padding(.horizontal)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: t.id) {
                    #if os(iOS)
                    if t.isError { Knock.failed() }
                    #endif
                    try? await Task.sleep(nanoseconds: t.isError ? 4_500_000_000 : 2_600_000_000)
                    if model.toast?.id == t.id { withAnimation(.easeOut(duration: 0.25)) { model.toast = nil } }
                }
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func words(_ t: Toast) -> some View {
        #if os(iOS)
        HStack(spacing: 11) {
            Image(systemName: t.isError ? "exclamationmark.triangle.fill" : "checkmark").font(.system(size: 14, weight: .bold)).foregroundColor(t.isError ? Theme.amber : Theme.accentBright)
            Text(t.text).font(.system(size: 15, weight: .medium)).foregroundColor(.white).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 19).padding(.vertical, 13)
        .frame(maxWidth: 520)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous), tint: Theme.hex(0x141011, 0.8))
        .fixedSize(horizontal: false, vertical: true)
        #else
        Text(t.text)
            .font(Theme.body).foregroundColor(.white).multilineTextAlignment(.center)
            .padding(.horizontal, 22).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(t.isError ? Theme.hex(0x3A2A0A) : Theme.hex(0x2B1A1D)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(t.isError ? Theme.amber : Theme.accentBright, lineWidth: 1))
        #endif
    }
}

/// The screen for a section, used by both the Apple TV rail and the iPhone tabs.
struct SectionScreen: View {
    let section: AppSection
    var body: some View {
        #if os(iOS)
        switch section {
        case .home: HomeScreen()
        case .live: LiveScreen()
        case .guide: GuideScreen()
        case .catchup: CatchupScreen()
        case .movies: FilmsScreen()
        case .series: SeriesScreen()
        case .search: SearchScreen()
        case .favourites: FavouritesScreen()
        case .recent: RecentScreen()
        case .downloads: DownloadsScreen()
        case .playlists: PlaylistsScreen()
        case .vpn: VpnScreen()
        case .settings: SettingsScreen()
        }
        #else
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
        #endif
    }
}

#if os(tvOS)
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
#endif
