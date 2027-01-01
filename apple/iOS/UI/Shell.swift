import SwiftUI

/// iPhone / iPad: a slim menu down the left side, and the chosen part of the app beside it.
struct PhoneShell: View {
    @EnvironmentObject var model: AppModel
    /// Goes up when the current menu item is tapped again, which brings its first page back.
    @State private var again = 0

    var body: some View {
        HStack(spacing: 0) {
            SideMenu { s in
                model.channelPage = nil
                if model.section == s { again += 1; model.looking = "" } else { model.section = s }
            }
            // A swipe from the edge of the glass goes back, as everywhere on the phone; here the menu is what's at the edge.
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { d in
                if d.translation.width > 55, abs(d.translation.height) < d.translation.width * 0.6 { PageBack.go() }
            })
            NavigationStack {
                VStack(spacing: 0) {
                    SectionHeader(section: model.section).zIndex(1)
                    SectionScreen(section: model.section).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .toolbar(.hidden, for: .navigationBar)
                .screenBackground()
                .channelPages()
            }
            .id("\(model.section.rawValue) \(again)")
            .transition(.rackFocus)
        }
        .animation(.easeOut(duration: 0.22), value: model.section)
    }
}

/// Leaves the page on top, as its button does.
@MainActor enum PageBack {
    static func go() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }
        guard let root = scene?.windows.first(where: \.isKeyWindow)?.rootViewController, root.presentedViewController == nil else { return }
        func deep(_ c: UIViewController) -> UINavigationController? {
            for k in c.children.reversed() { if let n = deep(k) { return n } }
            return (c as? UINavigationController).flatMap { $0.viewControllers.count > 1 && $0.transitionCoordinator == nil ? $0 : nil }
        }
        if let n = deep(root) { Knock.light(); n.popViewController(animated: true) }
    }
}

extension View {
    /// Where a channel's recordings or its whole guide open, from any list. Of several pages one over the other only the top one does that.
    func channelPages(when top: Bool = true) -> some View { modifier(ChannelPages(top: top)) }
}

private struct ChannelPages: ViewModifier {
    @EnvironmentObject var model: AppModel
    let top: Bool
    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: top ? $model.hasChannelPage : .constant(false)) { AChannelsPage() }
    }
}
private struct AChannelsPage: View {
    @EnvironmentObject var model: AppModel
    /// It stays what it is while it slides away.
    @State private var last: AppModel.ChannelPage?
    var body: some View {
        Group {
            if let p = model.channelPage ?? last { if p.catchup { RecordingsScreen(channel: p.channel) } else { ScheduleScreen(channel: p.channel) } }
        }
        .screenBackground().navigationBarTitleDisplayMode(.inline)
        .onAppear { last = model.channelPage ?? last }
    }
}

/// What NavigationStack is given has to be the same every time a page is drawn. A binding made of two closures looks new each time; it then asks
/// for its pages again, which draws them again: on iOS 26 for up to two minutes, and nothing else happens.
extension AppModel {
    var hasChannelPage: Bool { get { channelPage != nil } set { if !newValue, channelPage != nil { channelPage = nil } } }
    /// Whether a category is open in that part of the app (the Simple list).
    subscript(inside s: AppSection) -> Bool { get { within == s } set { if !newValue, within == s { within = nil } } }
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
            Image("logo").resizable().scaledToFit().frame(width: big ? 46 : low ? 30 : 36, height: big ? 46 : low ? 30 : 36)
                .shadow(color: Theme.accent.opacity(0.45), radius: 10)
                .padding(.top, low ? 10 : 8).padding(.bottom, low ? 2 : 6)
                .accessibilityHidden(true)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: big ? 8 : low ? 1 : 3) { ForEach(Self.top) { item($0, big) } }
                        .padding(.vertical, 2)
                }
                .onAppear { proxy.scrollTo(lit) }
                .onChange(of: model.section) { _ in withAnimation { proxy.scrollTo(lit) } }
                // Held sideways there's more menu than room: it fades where it goes on.
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: low ? 0.86 : 1), .init(color: low ? .clear : .black, location: 1)], startPoint: .top, endPoint: .bottom)
                        .padding(.horizontal, -20)
                }
            }
            item(.settings, big).padding(.bottom, low ? 2 : 6)
        }
        .frame(width: big ? 92 : 66)
        .background {
            LinearGradient(colors: [Theme.hex(0x141112, 0.92), Theme.hex(0x080607, 0.92)], startPoint: .leading, endPoint: .trailing).ignoresSafeArea()
        }
        .overlay(alignment: .trailing) {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Theme.hex(0xECE6E2, 0.26), location: 0.22), .init(color: Theme.hex(0xECE6E2, 0.07), location: 0.6), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom).frame(width: 0.8).ignoresSafeArea()
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: lit)
    }

    private func item(_ s: AppSection, _ big: Bool) -> some View {
        let on = lit == s
        return Button { Knock.chosen(); pick(s) } label: {
            VStack(spacing: 4) {
                Image(systemName: s.icon).font(.system(size: big ? 21 : 17, weight: .medium))
                    .foregroundStyle(on ? AnyShapeStyle(Theme.metalText) : AnyShapeStyle(Theme.dim))
                    .frame(height: big ? 26 : 21)
                Text(short(s)).font(.system(size: big ? 12 : 10, weight: on ? .semibold : .medium)).foregroundColor(on ? .white : Theme.dim).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(width: big ? 80 : 60, height: big ? 64 : height == .compact ? 47 : 51)
            .background { if on { Chosen(radius: 15).matchedGeometryEffect(id: "lit", in: space) } }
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

/// The name of the page, with what belongs to it beside it.
struct SectionHeader: View {
    @EnvironmentObject var model: AppModel
    let section: AppSection
    private var fromSettings: Bool { [.playlists, .vpn, .recent].contains(section) }

    var body: some View {
        HStack(spacing: 10) {
            if fromSettings {
                RoundGlass(icon: "chevron.left", label: "Back to Settings", size: 38) { model.section = .settings }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(section == .home ? greeting : section.title)
                    .font(.wide(section == .home ? 21 : 23, .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityAddTraits(.isHeader)
                if section == .home, model.activePlaylist != nil { PlaylistSwitcher(plain: true) }
            }
            Spacer(minLength: 4)
            if section == .movies || section == .series { LookField(section: section, beside: true); SortPicker() }
            if section == .live, model.playlists.count > 1 { PlaylistSwitcher() }
            if section == .home { VpnShield() }
        }
        .padding(.horizontal, Theme.pad)
        .frame(height: section == .home ? 56 : 52)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }
}

/// Whether a VPN is on, as a small shield that opens its page.
struct VpnShield: View {
    @EnvironmentObject var model: AppModel
    var go: (() -> Void)?
    var body: some View {
        let on = model.vpn == .active
        Button { Knock.light(); if let go { go() } else { model.section = .vpn } } label: {
            Image(systemName: on ? "lock.shield.fill" : "shield.slash").font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? AnyShapeStyle(Theme.metalText) : AnyShapeStyle(Theme.dim))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.lacquer)).overlay(Circle().strokeBorder(Theme.metal, lineWidth: 0.8))
                .overlay(alignment: .topTrailing) {
                    Circle().fill(on ? Theme.green : Theme.amber).frame(width: 8, height: 8).overlay(Circle().stroke(Theme.bg, lineWidth: 2)).offset(x: -2, y: 2)
                }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(model.vpn.label)
    }
}

/// Newest, rating or A to Z: buttons where there's room, otherwise a menu.
struct SortPicker: View {
    @EnvironmentObject var model: AppModel
    @Namespace private var space
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                ForEach(VodSort.allCases) { v in
                    let on = model.vodSort == v
                    Button { Knock.chosen(); withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { model.vodSort = v } } label: {
                        Text(v.rawValue).font(.system(size: 14, weight: .semibold)).foregroundColor(on ? .white : Theme.dim)
                            .padding(.horizontal, 15).frame(height: 34)
                            .background { if on { Chosen(radius: 17, light: false).matchedGeometryEffect(id: "sort", in: space) } }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Capsule().fill(Theme.lacquer)).overlay(Capsule().strokeBorder(Theme.metal, lineWidth: 0.8))
            .fixedSize()
            Menu {
                Picker("Order", selection: $model.vodSort) { ForEach(VodSort.allCases) { Text($0.rawValue).tag($0) } }
            } label: {
                Label(model.vodSort.rawValue, systemImage: "arrow.up.arrow.down").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    .fixedSize().padding(.horizontal, 13).frame(height: 36)
                    .background(Capsule().fill(Theme.lacquer)).overlay(Capsule().strokeBorder(Theme.metal, lineWidth: 0.8))
            }
        }
    }
}

/// A page's own top line, for pages opened from a list: a way back, and what the page is.
struct PageTop<Trailing: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 10) {
            RoundGlass(icon: "chevron.left", label: "Back", size: 42) { dismiss() }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, Theme.pad).padding(.top, 6)
    }
}
