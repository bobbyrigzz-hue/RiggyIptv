import SwiftUI
import UIKit

// The "Simple list" layout: what you watch stays on top, and under it there's one list at a time, across the whole
// screen: the menu, the categories, what's in one of them. Chosen in Settings, like the other two.

/// A page over the menu, or over another page.
enum ListStep: Hashable {
    /// A part of the app, and a category of that.
    case page(AppSection), inside(AppSection)
    /// What's opened from one of them and goes back to it.
    case aside(AppSection), categories, channel
    #if DEBUG
    case film
    #endif
}

/// The pages that are open, one over the other. They are values, and one place says what they look like. Pages that had their own ways on
/// (`navigationDestination(isPresented:)`, links in the bar) made iOS 26 go round in circles: NavigationStack asked them all again each time one of
/// them was drawn, which drew them again, for up to two minutes.
@MainActor final class ListRoad: ObservableObject {
    @Published var steps: [ListStep] = []
    /// Goes up when another page is asked for from somewhere else: whatever is open then goes with the whole stack.
    @Published fileprivate(set) var stack = 0
    func open(_ s: ListStep) { if steps.last != s { steps.append(s) } }
    fileprivate func jump(to all: [ListStep]) {
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { stack += 1; steps = all }
    }
}
private struct RoadKey: EnvironmentKey { static let defaultValue: ListRoad? = nil }
extension EnvironmentValues {
    /// Only there in the Simple list.
    var road: ListRoad? { get { self[RoadKey.self] } set { self[RoadKey.self] = newValue } }
}

/// The whole app in the Simple list layout.
struct ListShell: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.verticalSizeClass) private var height
    @StateObject private var road = ListRoad()
    /// The keyboard is there and needs the room. When it has gone, what was found is looked through: the picture stays small until something is chosen.
    @State private var typing = false
    @State private var choosing = false

    var body: some View {
        GeometryReader { g in
            // Sideways, and on an iPad, the picture stands beside the lists.
            let wide = height == .compact || g.size.width > 700, on = model.player != nil, small = (typing || choosing) && !wide
            let w = wide ? min(640, g.size.width * 0.47) : small ? 150 : g.size.width, h = w * 9 / 16
            let place = EdgeInsets(top: wide ? 8 : small ? 6 : 0, leading: small ? 12 : 0, bottom: 0, trailing: wide ? 12 : 0)
            ZStack(alignment: wide ? .topTrailing : .topLeading) {
                if on {
                    if !wide { Color.black.ignoresSafeArea() }
                    Color.clear.frame(width: w, height: h).background { light(wide) }.padding(place).accessibilityHidden(true)
                }
                pages
                    .overlay(alignment: .top) {
                        // A fine edge where the picture ends.
                        if on, !wide { LinearGradient(colors: [.clear, Theme.hex(0xECE6E2, 0.35), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 0.8).allowsHitTesting(false) }
                    }
                    .padding(wide ? .trailing : .top, !on ? 0 : wide ? w + 24 : small ? h + 14 : h)
                    .environment(\.leftHalf, wide && on)
                if on { ListStage(width: w, small: small, wide: wide).padding(place).transition(.opacity) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.9), value: model.player != nil)
        .animation(.spring(response: 0.36, dampingFraction: 0.9), value: typing || choosing)
        .onAppear { road.steps = wanted }
        // What the app wants to be open …
        .onChange(of: model.section) { _ in
            let w = wanted
            if road.steps.first == w.first { return }
            if road.steps.isEmpty { road.steps = w } else { road.jump(to: w) }
        }
        .onChange(of: model.within) { w in
            if let w { if w == model.section, !road.steps.contains(.inside(w)) { road.steps = wanted } }
            else if let i = road.steps.firstIndex(where: { if case .inside = $0 { return true } else { return false } }) { road.steps.removeSubrange(i...) }
        }
        .onChange(of: model.hasChannelPage) { there in
            if there { road.open(.channel) } else if let i = road.steps.firstIndex(of: .channel) { road.steps.removeSubrange(i...) }
        }
        // … and where somebody went back to.
        .onChange(of: road.steps) { now in
            if model.channelPage != nil, !now.contains(.channel) { model.channelPage = nil }
            if let w = model.within, !now.contains(.inside(w)) { model.within = nil }
            if now.isEmpty, model.section != .home { model.section = .home }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in if typing { choosing = model.seeking }; typing = false }
        .onChange(of: model.nowPlayingKey) { _ in choosing = false }
        .onChange(of: model.seeking) { if !$0 { choosing = false } }
    }

    /// A part of the app, a category in it, a channel's page over those.
    private var wanted: [ListStep] {
        let s = model.section
        if s == .home { return [] }
        return [.page(s)] + (model.within == s ? [.inside(s)] : []) + (model.channelPage != nil ? [.channel] : [])
    }

    /// The light of the picture on what's around it. Beside the lists it begins softly, where they end.
    private func light(_ wide: Bool) -> some View {
        RoomLight(reach: 110)
            .mask {
                HStack(spacing: 0) {
                    if wide { Color.clear.frame(width: 98); LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 70) }
                    Color.black
                }
            }
            .padding(-110)
    }

    private var pages: some View {
        NavigationStack(path: $road.steps) {
            ListMenu { model.section = $0 }
                .navigationTitle("Menu").toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: ListStep.self) { OpenPage(step: $0) }
        }
        .environment(\.road, road)
        .id(road.stack)
    }
}

private struct OpenPage: View {
    let step: ListStep
    #if DEBUG
    @EnvironmentObject var model: AppModel
    #endif
    var body: some View {
        switch step {
        case .page(let s): ListPage(section: s)
        case .inside(let s): ListInside(section: s)
        case .aside(let s): ListPage(section: s)
        case .categories: CategoryManagerView().screenBackground()
        case .channel: AChannelsPage()
        #if DEBUG
        case .film: if let m = model.movies.value?.movies.first { FilmScreen(movie: m) }
        #endif
        }
    }
}

/// The place of the picture, over all the pages. The player itself stands there (see PlayerView); beside it there's
/// what's on, where there's room for that.
private struct ListStage: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let width: CGFloat
    let small: Bool, wide: Bool

    var body: some View {
        let film = model.player.flatMap { p in p.items.first { $0.ref.key == model.nowPlayingKey } }
        if wide {
            VStack(alignment: .leading, spacing: 14) {
                place
                if let c = model.nowPlayingChannel { ScrollView(showsIndicators: false) { ChannelFacts(channel: c, later: 6).padding(.bottom, 20) } }
                else if let film { FilmWords(item: film, size: 17) }
            }
            .frame(width: width)
        } else {
            HStack(spacing: 14) {
                place
                if small {
                    if let c = model.nowPlayingChannel {
                        let on = model.nowNext(c, now: minute.now).0
                        VStack(alignment: .leading, spacing: 5) {
                            Text(on?.title ?? Tidy.channel(c.name).title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                            if let on { Text(Tidy.channel(c.name).title).font(.system(size: 12.5)).foregroundColor(Theme.muted).lineLimit(1); Meter(value: on.progress(at: minute.now), lit: true, height: 2.5) }
                        }
                        .padding(.trailing, 16)
                    } else if let film { FilmWords(item: film, size: 15).padding(.trailing, 16) }
                }
            }
        }
    }

    private var place: some View {
        Color.black.frame(width: width, height: width * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: wide || small ? 15 : 0, style: .continuous))
            .background(PlayersPlace(glides: true))
            .accessibilityHidden(true)
    }

    private struct FilmWords: View {
        let item: PlayItem
        let size: CGFloat
        var body: some View {
            let c = item.entry.called
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title).font(.system(size: size, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                if !c.detail.isBlank { Text(c.detail).font(.system(size: size - 2.5)).foregroundColor(Theme.muted).lineLimit(1) }
            }
        }
    }
}

// MARK: what the lists are made of

/// A line's box: black lacquer, or dark red glass for the chosen one.
struct ListBox: View {
    static let radius: CGFloat = 14
    var on = false
    var body: some View {
        if on { Chosen(radius: Self.radius) } else {
            let r = Self.radius + 2
            Image(uiImage: Self.lacquer).resizable(capInsets: EdgeInsets(top: r, leading: r, bottom: r, trailing: r), resizingMode: .stretch)
        }
    }

    /// Every line has one, so it's painted once, and then only stretched: that costs nothing while a list flies by.
    private static let lacquer: UIImage = {
        let size = CGSize(width: radius * 2 + 12, height: 60), format = UIGraphicsImageRendererFormat()
        format.scale = 3; format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { paint($0.cgContext, size) }
    }()
    private static func paint(_ c: CGContext, _ size: CGSize) {
        let edge = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.4, dy: 0.4), cornerRadius: radius)
        // The same as Theme.lacquer, a line at a time.
        c.saveGState(); edge.addClip()
        let shades: [[CGFloat]] = [[29, 25, 27], [19, 16, 17], [14, 12, 13]], lines = Int(size.height) * 3
        for y in 0..<lines {
            let at: CGFloat = CGFloat(y) / CGFloat(lines - 1) * 2
            let k: Int = min(1, Int(at)), f: CGFloat = at - CGFloat(k)
            func shade(_ i: Int) -> CGFloat { let from: CGFloat = shades[k][i], to: CGFloat = shades[k + 1][i]; return (from + (to - from) * f) / 255 }
            UIColor(red: shade(0), green: shade(1), blue: shade(2), alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: CGFloat(y) / 3, width: size.width, height: 1))
        }
        c.restoreGState()
        UIColor(white: 1, alpha: 0.085).setStroke(); edge.lineWidth = 0.8; edge.stroke()
    }
}

/// A category with how much is in it.
struct GroupLine: View {
    static let height: CGFloat = 53
    let title: String
    var pin = "", tag = ""
    var count: Int?
    /// A sign in front of the name, for the lists that are the viewer's own.
    var sign = ""
    var on = false, playing = false
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 11) {
                if !sign.isEmpty { Image(systemName: sign).font(.system(size: 15.5)).foregroundColor(on ? .white : Theme.accentBright).frame(width: 21) }
                else if !pin.isEmpty { PlacePin(place: pin, size: 21) }
                HStack(spacing: 7) {
                    // A long name is set a little smaller, and then has two lines.
                    let n = title.count
                    Text(title).font(.system(size: n > 34 ? 14 : n > 27 ? 15 : 16.5, weight: .semibold)).foregroundColor(on ? .white : Theme.ivory)
                        .lineLimit(n > 27 ? 2 : 1).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                    if !tag.isEmpty { Tag(text: tag) }
                }
                Spacer(minLength: 4)
                if playing { PlayingBars().frame(width: 15, height: 14).accessibilityLabel("Playing") }
                Text(count.map { $0 > 0 ? $0.formatted() : "–" } ?? "").font(.system(size: 15.5, weight: .medium)).monospacedDigit().foregroundColor(on ? .white.opacity(0.85) : Theme.dim).lineLimit(1).fixedSize()
            }
            .padding(.leading, 14).padding(.trailing, 15)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ListBox(on: on))
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .padding(.horizontal, 12).padding(.vertical, 3.5)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// "Channels 14" between the lines of a list.
private struct ListTitle: View {
    let text: String
    let count: Int
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).font(.wide(14, .bold)).foregroundColor(.white)
            Text(count.formatted()).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.bottom, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// The bar over a page of the simple list is the system's own, so that a swipe goes back as everywhere on the phone. In the middle
    /// it has the page's name, and at its end what belongs to the page.
    func listBar<T: View>(_ title: String, @ViewBuilder tools: () -> T) -> some View {
        VStack(spacing: 0) {
            // Whatever scrolls ends below the bar.
            Color.clear.frame(height: 1)
            frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .screenBackground()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title).font(.wide(17, .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) { tools() }
        }
    }
}

/// The way to Settings, from every page.
private struct Gear: View {
    @Environment(\.road) private var road
    var body: some View { Button { road?.open(.aside(.settings)) } label: { ListSign(icon: "gearshape") }.accessibilityLabel("Settings") }
}

private struct ListSign: View {
    let icon: String
    var body: some View { Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundColor(.white) }
}

// MARK: the menu

/// The first page: the three big parts of the app with their pictures, and the others as lines.
struct ListMenu: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var downloads = DownloadManager.shared
    let go: (AppSection) -> Void
    private static let others: [AppSection] = [.favourites, .guide, .catchup, .downloads, .search, .settings]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image("logo").resizable().scaledToFit().frame(width: 36, height: 36).shadow(color: Theme.accent.opacity(0.4), radius: 9).accessibilityHidden(true)
                if model.playlists.count > 1 { PlaylistSwitcher() } else { Wordmark(size: 20) }
                Spacer(minLength: 4)
                VpnShield { go(.vpn) }
            }
            .padding(.horizontal, 16).frame(height: 56).zIndex(1)
            if model.activePlaylist == nil { Welcome() } else { list }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
    }

    private var list: some View {
        GeometryReader { g in
            // A phone held sideways has room for all of it side by side.
            let two = g.size.width > 620 && g.size.height < 480
            SoftScroll(bars: false) {
                VStack(spacing: 10) {
                    OfflineNote()
                    EndingNote().frame(maxWidth: .infinity, alignment: .leading)
                    LandsNote()
                    if two { HStack(alignment: .top, spacing: 12) { big; lines } } else { big; lines }
                }
                .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, two ? 12 : 34)
                .frame(maxWidth: two ? 900 : 620).frame(maxWidth: .infinity)
            }
        }
    }

    private var big: some View {
        VStack(spacing: 10) {
            if let last { ResumeStrip(line: last) }
            ForEach([AppSection.live, .movies, .series]) { banner($0) }
        }
    }

    private var lines: some View { VStack(spacing: 7) { ForEach(Self.others) { line($0) } } }

    /// What was watched last, or comes next in a series; not what's on already.
    private var last: GoingOn? {
        let on = model.player == nil ? "" : model.nowPlayingKey
        let channel = model.visibleHistory.filter { $0.ref.kind == .live && $0.ref.key != on }.max { $0.updatedAt < $1.updatedAt }
        return [model.goingOn.first { $0.entry.ref.key != on }, channel.map { GoingOn(entry: $0, why: .begun) }].compactMap { $0 }.max { $0.entry.updatedAt < $1.entry.updatedAt }
    }

    private func banner(_ s: AppSection) -> some View {
        Button { Knock.light(); go(s) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(.wide(19.5, .bold)).foregroundColor(.white)
                Text(detail(s)).font(.system(size: 14)).monospacedDigit().foregroundColor(Theme.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
            .background(alignment: .trailing) {
                LivingPicture(name: s == .live ? "lens" : s == .movies ? "reel" : "tv", plays: false).frame(width: 224)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.6)], startPoint: .leading, endPoint: .trailing))
            }
            .background(Theme.hex(0x0B0809))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay { MetalEdge(radius: 20) }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore).accessibilityLabel("\(s.title), \(detail(s))").accessibilityAddTraits(.isButton)
    }

    private func line(_ s: AppSection) -> some View {
        let n = s == .favourites ? model.visibleFavourites.count : s == .downloads ? downloads.records.count : 0
        return Button { Knock.light(); go(s) } label: {
            HStack(spacing: 13) {
                IconPlate(icon: s.icon, size: 32)
                Text(s.title).font(.system(size: 16.5, weight: .semibold)).foregroundColor(Theme.ivory).lineLimit(1)
                Spacer(minLength: 6)
                if s == .downloads, !downloads.progress.isEmpty { Circle().fill(Theme.accentBright).frame(width: 7, height: 7) }
                if n > 0 { Text(n.formatted()).font(.system(size: 15.5, weight: .medium)).monospacedDigit().foregroundColor(Theme.dim) }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.dim.opacity(0.8))
            }
            .padding(.leading, 11).padding(.trailing, 15).frame(minHeight: 50)
            .background(ListBox())
            .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(n > 0 ? "\(s.title), \(n)" : s.title)
    }

    private func detail(_ s: AppSection) -> String {
        func count(_ n: Int?, _ one: String, _ many: String, _ other: String) -> String { n.map { $0 > 0 ? counted($0, one, many) : other } ?? other }
        switch s {
        case .live: return count(model.liveShown.value.map { model.groupCounts[.live]?[AppModel.all] ?? $0.channels.count }, "channel", "channels", "Watch now")
        case .movies: return count(model.moviesShown.value?.movies.count, "movie", "movies", "Every movie")
        default: return count(model.seriesShown.value?.series.count, "series", "series", "Box sets")
        }
    }
}

// MARK: a page over the menu

/// The categories of Live TV, films and series, or another part of the app with its bar.
struct ListPage: View {
    @EnvironmentObject var model: AppModel
    let section: AppSection

    var body: some View {
        let parts = [AppSection.live, .movies, .series, .catchup].contains(section)
        Group { if parts { ListGroups(section: section) } else { SectionScreen(section: section) } }
            .listBar(section.title) {
                if parts, section != .catchup { GroupOrderMenu(section: section) }
                if ![.settings, .playlists, .vpn, .recent].contains(section) { Gear() }
            }
    }
}

/// (For menus in the bar: the same bindings every time they're drawn.)
private extension AppModel {
    var groupOrder: GroupOrder { get { settings.groupOrder } set { Knock.chosen(); setGroupOrder(newValue) } }
    var channelsByName: Bool { get { settings.channelsByName } set { Knock.chosen(); setChannelsByName(newValue) } }
}

/// The order of the categories, and the way to those that are hidden.
private struct GroupOrderMenu: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.road) private var road
    let section: AppSection
    var body: some View {
        let groups = section == .movies ? model.moviesShown.value?.groups : section == .series ? model.seriesShown.value?.groups : model.liveShown.value?.groups
        let countries = Trees.of(groups ?? []).branches.filter { !$0.place.isEmpty }.count > 1
        Menu {
            Picker("Order", selection: $model.groupOrder) {
                ForEach(GroupOrder.allCases.filter { $0 != .country || countries }, id: \.self) { Text($0.label).tag($0) }
            }
            if countries || model.lands != nil { Button { model.choosingLands = true } label: { Label(model.lands.map { "Countries: " + Lands.words($0) } ?? "Choose countries", systemImage: "globe") } }
            Button { road?.open(.categories) } label: { Label("Hide or lock categories", systemImage: "eye.slash") }
        } label: { ListSign(icon: "arrow.up.arrow.down") }
        .accessibilityLabel("Order of the categories")
    }
}

/// The categories, one under the other. What's typed is looked for among them and in everything that's in them.
private struct ListGroups: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let section: AppSection
    @StateObject private var channels = NameFinder<Channel>()
    @StateObject private var films = NameFinder<Movie>()
    @StateObject private var shows = NameFinder<Series>()
    /// Every category that was found is listed, not only the first few.
    @State private var whole = false

    private enum Line { case group(String), title(String, Int), more(Int), channel(Channel), lock }

    var body: some View {
        Group {
            if model.activePlaylist == nil { NoPlaylistView() } else {
                switch section {
                case .movies:
                    LoadSwitch(load: model.moviesShown, loadingText: "Loading movies…", retry: { model.ensureMovies(force: true) }) { lib in
                        let all = found(in: lib.groups)
                        page(lib.groups) { FoundWall(finder: films, noun: "movie", categories: all.count, pulse: "\(model.looking)|\(whole)", tile: { FilmTile(movie: $0) }, top: { hits(all, lib.groups) }) }
                            .onAppear { look(lib.movies) }.onChange(of: model.looking) { _ in look(lib.movies) }.onChange(of: lib.movies.count) { _ in look(lib.movies) }
                    }
                    .onAppear { model.ensureMovies() }
                case .series:
                    LoadSwitch(load: model.seriesShown, loadingText: "Loading series…", retry: { model.ensureSeries(force: true) }) { lib in
                        let all = found(in: lib.groups)
                        page(lib.groups) { FoundWall(finder: shows, noun: "series", categories: all.count, pulse: "\(model.looking)|\(whole)", tile: { SeriesTile(series: $0) }, top: { hits(all, lib.groups) }) }
                            .onAppear { look(lib.series) }.onChange(of: model.looking) { _ in look(lib.series) }.onChange(of: lib.series.count) { _ in look(lib.series) }
                    }
                    .onAppear { model.ensureSeries() }
                default:
                    LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                        let groups = section == .live ? lib.groups : lib.groups.filter { (model.groupCounts[.catchup]?[$0] ?? 0) > 0 }
                        page(groups) { found(groups) }
                            .onAppear { look(lib.channels) }.onChange(of: model.looking) { _ in look(lib.channels) }.onChange(of: lib.channels.count) { _ in look(lib.channels) }
                    }
                }
            }
        }
    }

    private func page<V: View>(_ groups: [String], @ViewBuilder found: () -> V) -> some View {
        VStack(spacing: 0) {
            SearchField(text: $model.looking, prompt: section == .movies ? "Movie or category" : section == .series ? "Series or category" : "Channel or category", height: 46)
                .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 7).zIndex(1)
            if model.looking.isBlank { list(groups) } else { found() }
        }
        .frame(maxWidth: 760).frame(maxWidth: .infinity)
        .onChange(of: model.looking) { _ in whole = false }
    }

    // MARK: all of them

    @ViewBuilder private func list(_ groups: [String]) -> some View {
        let whole = model.groupCounts[section]?[AppModel.all]
        if section == .catchup, whole == 0 {
            MessageView(icon: "clock.arrow.circlepath", title: "No catch-up in this playlist", text: "Your provider doesn't keep recordings for these channels.", art: "clock")
        } else {
            let own = section == .catchup ? [] : [AppModel.favouritesGroup] + (section == .live && recent > 0 ? [AppModel.recent] : [])
            lines((own + [AppModel.all] + Trees.inOrder(groups, model.settings.groupOrder)).map(Line.group) + (locks ? [.lock] : []), groups,
                  stamp: "\(section)|\(own.count)|\(locks)|\(model.settings.groupOrder)|\(groups.count)|\(groups.first ?? "")|\(groups.last ?? "")|\(model.settings.tidyNames)")
        }
    }

    private func lines(_ all: [Line], _ groups: [String], stamp: String) -> some View {
        let tree = Trees.of(groups), pins = Set(groups.map { Names.pin(Tidy.group($0)) }).count > 1
        let chosen = model.lastGroup[section], on = playingGroups, saved = favourites
        return BigList(count: all.count, stamp: stamp, pulse: "\(model.rowPulse(minute.now))|\(chosen ?? "")|\(saved)|\(recent)|\(model.groupCounts[section]?[AppModel.all] ?? -1)|\(whole)|\(model.parentalUnlocked)", height: GroupLine.height,
                       tall: { i in if case .title = all[i] { return 38 } else if case .channel = all[i] { return ChannelLine.boxHeight } else { return nil } },
                       go: { chosen.flatMap { c in all.firstIndex { if case .group(let g) = $0 { return g == c } else { return false } } } },
                       insets: UIEdgeInsets(top: SoftEdge.height, left: 0, bottom: 30, right: 0)) { i in
            if i < all.count {
                switch all[i] {
                case .group(let g): group(g, tree, pins: pins, on: g == chosen, playing: on.contains(g), saved: saved)
                case .title(let t, let n): ListTitle(text: t, count: n)
                case .more(let n): Button("Show all \(n)") { whole = true }.font(.system(size: 14.5, weight: .semibold)).foregroundColor(Theme.muted).buttonStyle(.plain).frame(maxWidth: .infinity, maxHeight: .infinity)
                // Those behind the PIN are there once it has been typed.
                case .lock:
                    let there = model.parentalUnlocked
                    GroupLine(title: there ? "Lock the categories again" : "Show locked categories", count: nil, sign: there ? "lock.open.fill" : "lock.fill") { Knock.light(); if there { model.lockAgain() } else { model.requestUnlock() } }
                case .channel(let c):
                    let context = channels.found ?? []
                    if section == .catchup { RecordingLine(model: model, channel: c, boxed: true) } else { ChannelLine(model: model, channel: c, context: context, beside: true, boxed: true, pulse: model.rowPulse(minute.now)) }
                }
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .softTop()
    }

    @ViewBuilder private func group(_ g: String, _ tree: CategoryTree, pins: Bool, on: Bool, playing: Bool, saved: Int) -> some View {
        let own = Self.own.contains(g), p = Tidy.group(g), title = own ? model.groupTitle(g, in: section) : tree.plain(g)
        let line = GroupLine(title: title, pin: own || !pins ? "" : Names.pin(p), tag: own ? "" : p.tags.first.flatMap { title.hasSuffix($0) ? nil : $0 } ?? "",
                             count: g == AppModel.favouritesGroup ? saved : g == AppModel.recent ? recent : model.groupCounts[section]?[g],
                             sign: g == AppModel.favouritesGroup ? "heart.fill" : g == AppModel.recent ? "clock.fill" : "", on: on, playing: playing) { open(g) }
        if own { line } else {
            line.contextMenu {
                Button { open(g) } label: { Label("Open", systemImage: "list.bullet") }
                Button { hide(g) } label: { Label("Hide this category", systemImage: "eye.slash") }
            }
        }
    }

    private func open(_ g: String) {
        Knock.light()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        model.lastGroup[section] = g
        model.within = section
    }

    private var kind: CategoryKind { section == .movies ? .movie : section == .series ? .series : .live }
    /// Some of the categories are behind the PIN.
    private var locks: Bool { model.hasPin && model.allGroups(kind).contains { model.isLocked(kind, $0) } }

    private func hide(_ g: String) {
        let name = Tidy.group(g).title
        func now() { model.setHidden(kind, g, true); model.show("“\(name)” is hidden. You'll find it in Settings, under Categories and PIN.") }
        if model.hasPin && !model.parentalUnlocked { model.requestUnlock { now() } } else { now() }
    }

    /// Where the channel that's on is from.
    private var playingGroups: Set<String> {
        guard section == .live, model.player != nil, let c = model.nowPlayingChannel else { return [] }
        // From the category it was chosen in, if it's in that one.
        if let g = model.lastGroup[.live], c.isIn(g) { return [g] }
        return [c.group]
    }

    /// The ones that aren't the provider's.
    static let own: Set<String> = [AppModel.all, AppModel.favouritesGroup, AppModel.recent]
    private var recent: Int { section == .live ? model.recentChannels.count : 0 }
    private var favourites: Int {
        let kind: ContentKind = section == .movies ? .movie : section == .series ? .series : .live
        return kind == .live ? model.favouriteChannels.count : model.visibleFavourites.reduce(0) { $0 + ($1.ref.kind == kind ? 1 : 0) }
    }

    // MARK: what was typed

    private func look(_ all: [Movie]) { films.look(for: model.looking, in: all, stamp: "\(all.count)|\(all.first?.ref.key ?? "")|\(all.last?.ref.id ?? "")") { $0.name } }
    private func look(_ all: [Series]) { shows.look(for: model.looking, in: all, stamp: "\(all.count)|\(all.first?.ref.key ?? "")|\(all.last?.ref.id ?? "")") { $0.name } }
    private func look(_ all: [Channel]) {
        guard !model.looking.isBlank || channels.found != nil else { return }
        let these = section == .catchup ? all.filter(\.hasCatchup) : all
        channels.look(for: model.looking, in: these, stamp: "\(these.count)|\(these.first?.ref.key ?? "")|\(these.last?.ref.id ?? "")") { $0.name }
    }

    /// The categories with these words in their name, in their order.
    private func found(in groups: [String]) -> [String] {
        model.looking.isBlank ? [] : Trees.found(model.looking, in: Trees.inOrder(groups, model.settings.groupOrder))
    }

    /// The categories that were found, over the posters.
    @ViewBuilder private func hits(_ all: [String], _ groups: [String]) -> some View {
        let tree = Trees.of(groups), pins = Set(groups.map { Names.pin(Tidy.group($0)) }).count > 1
        if !all.isEmpty {
            VStack(spacing: 0) {
                ForEach(all.prefix(whole || all.count <= 5 ? 200 : 4), id: \.self) { g in group(g, tree, pins: pins, on: false, playing: false, saved: 0).frame(height: GroupLine.height) }
                if all.count > 5, !whole { Button("Show all \(all.count)") { whole = true }.font(.system(size: 14.5, weight: .semibold)).foregroundColor(Theme.muted).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44) }
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder private func found(_ groups: [String]) -> some View {
        let all = found(in: groups), list = (channels.found ?? []).filter { !Names.isHeading($0.name) }
        if all.isEmpty && list.isEmpty {
            if channels.found == nil { LoadingView(text: "Searching…") }
            else { MessageView(icon: "magnifyingglass", title: "Nothing found", text: "No channel and no category has “\(channels.answered.trimmed)” in its name. Fewer letters find more.", art: "search") }
        } else {
            let few = !whole && all.count > 5
            let first: [Line] = all.isEmpty ? [] : [.title("Categories", all.count)] + all.prefix(few ? 4 : 400).map(Line.group) + (few ? [.more(all.count)] : [])
            lines(first + (list.isEmpty ? [] : [.title("Channels", list.count)] + list.map(Line.channel)), groups, stamp: "found|\(channels.answered)|\(model.looking)")
        }
    }
}

/// A category's channels, films or series.
struct ListInside: View {
    @EnvironmentObject var model: AppModel
    let section: AppSection
    private var group: String { model.lastGroup[section] ?? AppModel.all }
    #if DEBUG
    @Environment(\.road) private var road
    #endif

    var body: some View {
        let groups = section == .movies ? model.moviesShown.value?.groups : section == .series ? model.seriesShown.value?.groups : model.liveShown.value?.groups
        let own = ListGroups.own.contains(group)
        Group {
            switch section {
            case .movies: FilmsScreen(inside: true)
            case .series: SeriesScreen(inside: true)
            case .catchup: CatchupScreen(inside: true).frame(maxWidth: 760).frame(maxWidth: .infinity)
            default: ListChannels(group: group)
            }
        }
        .listBar(own ? model.groupTitle(group, in: section) : Trees.of(groups ?? []).plain(group)) {
            if section == .live, group == AppModel.favouritesGroup { if model.favouriteChannels.count > 1 { Button { model.sorting = true } label: { ListSign(icon: "arrow.up.arrow.down") }.accessibilityLabel("Change the order") } }
            else if section != .catchup, group != AppModel.recent { order }
            Gear()
        }
        #if DEBUG
        // For a picture of a film's page over this one.
        .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { if $0.object as? String == "film" { road?.open(.film) } }
        #endif
    }

    private var order: some View {
        Menu {
            if section == .live {
                Picker("Order", selection: $model.channelsByName) {
                    Text(GroupOrder.sent.label).tag(false); Text(GroupOrder.name.label).tag(true)
                }
            } else {
                Picker("Order", selection: $model.vodSort) { ForEach(VodSort.allCases) { Text($0.rawValue).tag($0) } }
            }
        } label: { ListSign(icon: "arrow.up.arrow.down") }
        .accessibilityLabel("Order")
    }
}

/// The channels of a category across the whole page. The first tap plays one on top, the second fills the screen.
private struct ListChannels: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    @StateObject private var shelf = Shelf<Channel>()
    @StateObject private var finder = NameFinder<Channel>()
    /// What was watched last stays in this order while the page is open, also when one of them is watched now.
    @State private var opened = UUID().uuidString
    let group: String

    var body: some View {
        LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
            let byName = model.settings.channelsByName && !ListGroups.own.subtracting([AppModel.all]).contains(group)
            let key = group == AppModel.recent ? opened : model.channelListKey(lib, group) + (byName ? "|A" : "")
            VStack(spacing: 0) {
                if shelf.items.count > 20 {
                    SearchField(text: $model.lookingWithin, prompt: "Find a channel here", height: 44).padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 7).zIndex(1)
                }
                list
            }
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            .onAppear { model.fill(shelf, lib, group, key, byName: byName) }
            .onChange(of: key) { k in model.lookingWithin = ""; model.fill(shelf, lib, group, k, byName: byName) }
            .onChange(of: model.lookingWithin) { finder.look(for: $0, in: shelf.items, stamp: shelf.key) { $0.name } }
        }
    }

    @ViewBuilder private var list: some View {
        let items = finder.found ?? shelf.items
        if shelf.key.isEmpty {
            LoadingView(text: "Loading channels…")
        } else if items.isEmpty {
            if finder.found != nil { MessageView(icon: "magnifyingglass", title: "Nothing found", text: "No channel here has “\(finder.answered.trimmed)” in its name.", art: "search") }
            else if group == AppModel.favouritesGroup { MessageView(icon: "heart", title: "No favourite channels yet", text: "Hold a channel to add it.", art: "heart") }
            else { MessageView(icon: "tv", title: "No channels here") }
        } else {
            BigList(count: items.count, stamp: finder.found == nil ? shelf.key : "\(shelf.key)|\(finder.answered)", pulse: model.rowPulse(minute.now), height: ChannelLine.boxHeight,
                    tall: { Names.isHeading(items[$0].name) ? 42 : nil },
                    go: { model.placeOfPlaying(items) }, goKey: "\(shelf.key)|\(model.player == nil ? "" : model.nowPlayingKey)",
                    insets: UIEdgeInsets(top: shelf.items.count > 20 ? SoftEdge.height : 1, left: 0, bottom: 30, right: 0)) { i in
                if i < items.count { ChannelLine(model: model, channel: items[i], context: items, beside: true, boxed: true, pulse: model.rowPulse(minute.now)) }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .softTop()
        }
    }
}
