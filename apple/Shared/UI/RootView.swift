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

    var body: some View {
        ZStack(alignment: .bottom) {
            #if os(tvOS)
            TvShell()
            #else
            if model.settings.layout == .classic { ClassicShell() } else { PhoneShell() }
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
        .onChange(of: model.player != nil && !model.playerMini) { LivingPictureView.covered = $0 }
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
                .padding(.bottom, Theme.tv ? 50 : 24)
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
/// iPhone / iPad: a slim menu down the left side, and the chosen part of the app beside it.
struct PhoneShell: View {
    @EnvironmentObject var model: AppModel
    /// Goes up when the current menu item is tapped again, which brings its first page back.
    @State private var again = 0

    var body: some View {
        HStack(spacing: 0) {
            SideMenu { s in
                model.channelPage = nil
                if model.section == s { again += 1 } else { model.section = s }
            }
            VStack(spacing: 0) {
                NavigationStack {
                    VStack(spacing: 0) {
                        SectionHeader(section: model.section)
                        SectionScreen(section: model.section).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .toolbar(.hidden, for: .navigationBar)
                    .screenBackground()
                    .navigationDestination(isPresented: Binding(get: { model.channelPage != nil }, set: { if !$0 { model.channelPage = nil } })) {
                        if let p = model.channelPage {
                            Group { if p.catchup { CatchupView(channel: p.channel) } else { ScheduleView(channel: p.channel) } }
                                .screenBackground().navigationBarTitleDisplayMode(.inline)
                        }
                    }
                }
                .id("\(model.section.rawValue) \(again)")
                .transition(.rackFocus)
            }
        }
        .animation(.easeInOut(duration: 0.34), value: model.section)
    }
}

/// The menu: the parts you use most, with settings at the bottom.
struct SideMenu: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.verticalSizeClass) private var height
    @ObservedObject private var downloads = DownloadManager.shared
    @Namespace private var space
    let pick: (AppSection) -> Void

    private static let top: [AppSection] = [.home, .search, .live, .guide, .catchup, .movies, .series, .favourites, .downloads]

    /// Playlists, VPN and history are reached from Settings, so Settings stays lit there.
    private var lit: AppSection { [.playlists, .vpn, .recent].contains(model.section) ? .settings : model.section }

    var body: some View {
        let low = height == .compact     // a phone held sideways
        let big = size == .regular && !low
        VStack(spacing: 6) {
            Image("logo").resizable().scaledToFit().frame(width: big ? 48 : low ? 32 : 38, height: big ? 48 : low ? 32 : 38)
                .padding(.top, low ? 10 : 8).padding(.bottom, low ? 2 : 6)
                .accessibilityHidden(true)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: big ? 8 : low ? 1 : 4) { ForEach(Self.top) { item($0, big) } }
                        .padding(.vertical, 2)
                }
                .onAppear { proxy.scrollTo(lit) }
                .onChange(of: model.section) { _ in withAnimation { proxy.scrollTo(lit) } }
            }
            item(.settings, big).padding(.bottom, low ? 2 : 6)
        }
        .frame(width: big ? 92 : 66)
        .background(Theme.rail.opacity(0.6).ignoresSafeArea())
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: lit)
    }

    private func item(_ s: AppSection, _ big: Bool) -> some View {
        let on = lit == s
        return Button { pick(s) } label: {
            VStack(spacing: 4) {
                Image(systemName: s.icon).font(.system(size: big ? 21 : 17, weight: .medium))
                    .frame(height: big ? 26 : 21)
                Text(short(s)).font(.system(size: big ? 12 : 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundColor(on ? .white : Theme.dim)
            .frame(width: big ? 78 : 58, height: big ? 64 : height == .compact ? 47 : 52)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.selected)
                        .matchedGeometryEffect(id: "lit", in: space)
                }
            }
            .overlay(alignment: .topTrailing) {
                if s == .downloads && !downloads.progress.isEmpty {
                    Circle().fill(Theme.accentBright).frame(width: 8, height: 8).padding(7)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(s)
        .accessibilityLabel(s.title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func short(_ s: AppSection) -> String {
        switch s {
        case .live: return "Live"
        case .guide: return "Guide"
        default: return s.title
        }
    }
}

/// The name of the page, with the playlist in use beside it.
struct SectionHeader: View {
    @EnvironmentObject var model: AppModel
    let section: AppSection

    var body: some View {
        HStack(spacing: 8) {
            if [.playlists, .vpn, .recent].contains(section) {
                Button { model.section = .settings } label: {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                        .frame(width: 36, height: 36).background(Circle().fill(Theme.panel2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to Settings")
            }
            Text(section == .home ? greeting : section.title)
                .font(.system(size: 26, weight: .heavy)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if section == .movies || section == .series { SortPicker() }
            if section == .home || section == .live {
                if model.playlists.count > 1 { PlaylistSwitcher(compact: true) }
                if section == .home { VpnPill() }
            }
        }
        .padding(.horizontal, Theme.pad)
        .frame(height: 50)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }
}

/// Newest, rating or A to Z: buttons where there's room, otherwise a menu.
struct SortPicker: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ForEach(VodSort.allCases) { v in
                    let on = model.vodSort == v
                    Button { model.vodSort = v } label: {
                        Text(v.rawValue).font(.system(size: 14, weight: .semibold)).foregroundColor(on ? .white : Theme.dim)
                            .padding(.horizontal, 15).frame(height: 36)
                            .background { if on { Capsule().fill(Theme.panel2).overlay(Capsule().strokeBorder(Theme.metal, lineWidth: 1)) } }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .fixedSize()
            Menu {
                Picker("Order", selection: $model.vodSort) { ForEach(VodSort.allCases) { Text($0.rawValue).tag($0) } }
            } label: {
                Label(model.vodSort.rawValue, systemImage: "arrow.up.arrow.down").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    .fixedSize().padding(.horizontal, 12).frame(height: 36)
                    .background(Capsule().fill(Theme.panel2).overlay(Capsule().strokeBorder(Theme.metal, lineWidth: 1)))
            }
        }
    }
}
#endif
