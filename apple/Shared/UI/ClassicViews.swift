#if os(iOS)
import SwiftUI

// The "Classic box" layout: one row of big pictures to slide through, a numbered channel list
// beside the picture, and channel numbers you can type. Chosen in Settings; "Modern" is the other one.

/// The whole app in the Classic box layout: no side menu, just the row of pictures and a way back to it.
struct ClassicShell: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if model.section == .home {
                    ClassicHome()
                } else {
                    ClassicBar(section: model.section)
                    Group { if model.section == .live { ClassicLive() } else { SectionScreen(section: model.section) } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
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
        .id(model.section)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.18), value: model.section)
    }
}

/// The time, kept up to date.
struct ClassicClock: View {
    @EnvironmentObject var model: AppModel
    var size: CGFloat = 20
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { _ in
            Text(Fmt.clock(nowMs(), use24h: model.settings.use24h)).font(.system(size: size, weight: .semibold)).monospacedDigit()
                .foregroundStyle(Theme.metalText).lineLimit(1).fixedSize()
        }
    }
}

/// The top of every page except the menu: back to the menu, the page's name, and the time.
struct ClassicBar: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.verticalSizeClass) private var height
    let section: AppSection

    var body: some View {
        // Films and series have the order button there, which needs the room on a narrow screen.
        let room = size == .regular || height == .compact || !(section == .movies || section == .series)
        HStack(spacing: 0) {
            Button { model.channelPage = nil; model.section = .home } label: {
                Image(systemName: "square.grid.2x2.fill").font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel2))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Main menu")
            .padding(.leading, 14)
            SectionHeader(section: section)
            if room { ClassicClock().padding(.trailing, 16) }
        }
        .frame(height: 56)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.metal).frame(height: 1).opacity(0.6) }
    }
}

// MARK: the menu

struct ClassicHome: View {
    @EnvironmentObject var model: AppModel
    static let items: [AppSection] = [.live, .movies, .series, .guide, .catchup, .favourites, .search, .downloads, .settings]
    /// The row goes round and round: place 9 is the first picture again.
    static func item(_ place: Int) -> AppSection { items[((place % items.count) + items.count) % items.count] }
    /// Which place is in the middle; remembered for next time.
    @State private var spot = UserDefaults.standard.integer(forKey: "classicSpot")
    @State private var row = BoxRow()

    static func picture(_ s: AppSection) -> String {
        switch s {
        case .live: return "lens"
        case .movies: return "reel"
        case .series: return "tv"
        case .guide: return "guide"
        case .catchup: return "clock"
        case .favourites: return "heart"
        case .search: return "search"
        case .downloads: return "download"
        default: return "gear"
        }
    }

    var body: some View {
        GeometryReader { g in
            let low = g.size.height < 500          // a phone held sideways
            let side = min(low ? g.size.height * 0.50 : g.size.height * 0.34, g.size.width * 0.56, 400)
            VStack(spacing: 0) {
                top(low)
                Spacer(minLength: 0)
                carousel(side, g.size.width)
                name.padding(.top, low ? 6 : 16)
                Spacer(minLength: 0)
                if low {
                    if let e = resume { ResumeBar(entry: e) { model.playEntry(e) }.padding(.horizontal, 16).padding(.bottom, 8).frame(maxWidth: 620) }
                } else {
                    recent(rows: max(1, min(5, Int((g.size.height * 0.60 - side) / 60)))).padding(.horizontal, 16).padding(.bottom, 14).frame(maxWidth: 760)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }

    private func top(_ low: Bool) -> some View {
        HStack(spacing: 10) {
            Image("logo").resizable().scaledToFit().frame(width: 38, height: 38).accessibilityHidden(true)
            if model.playlists.count > 1 { PlaylistSwitcher(compact: true) } else { Wordmark(size: 20) }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                ClassicClock(size: low ? 24 : 30)
                if !low { Text(Date(), format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1) }
            }
        }
        .padding(.horizontal, 18).padding(.top, 8)
    }

    // MARK: the row of pictures

    private func carousel(_ side: CGFloat, _ width: CGFloat) -> some View {
        ZStack {
            // The shelf the pictures stand on.
            Rectangle().fill(LinearGradient(colors: [.clear, Theme.hex(0x1D1113, 0.9), .clear], startPoint: .leading, endPoint: .trailing))
                .frame(height: side * 0.62)
                .overlay(alignment: .top) { shelfEdge }.overlay(alignment: .bottom) { shelfEdge }
            BoxRowView(row: row, side: side, start: spot) { place in
                spot = place
                UserDefaults.standard.set(place, forKey: "classicSpot")
            } open: { model.section = Self.item($0) }
        }
        .frame(width: width, height: side)
    }

    private var shelfEdge: some View {
        LinearGradient(colors: [.clear, Theme.hex(0xECE6E2, 0.45), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1)
    }

    /// The name of the picture in the middle, with an arrow each side.
    private var name: some View {
        let s = Self.item(spot)
        return HStack(spacing: 4) {
            arrow("chevron.left", "Previous") { row.move(by: -1) }
            VStack(spacing: 2) {
                Text(s.title).font(.system(size: 28, weight: .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                Text(detail(s)).font(.system(size: 14)).foregroundColor(Theme.muted).lineLimit(1)
            }
            .frame(width: 220)
            .id(s).transition(.opacity)
            arrow("chevron.right", "Next") { row.move(by: 1) }
        }
    }

    private func arrow(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundColor(.white).frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func detail(_ s: AppSection) -> String {
        func count(_ n: Int?, _ word: String, _ other: String) -> String { n.map { $0 > 0 ? "\($0.formatted()) \(word)" : other } ?? other }
        switch s {
        case .live: return count(model.liveShown.value?.channels.count, "channels", "Watch now")
        case .movies: return count(model.moviesShown.value?.movies.count, "films", "Films")
        case .series: return count(model.seriesShown.value?.series.count, "series", "Box sets")
        case .guide: return "What's on now and next"
        case .catchup: return "Programmes you missed"
        case .favourites: return count(model.visibleFavourites.count, "saved", "Nothing saved yet")
        case .search: return "Channels, films and series"
        case .downloads: return "Watch without internet"
        default: return "Playlists, layout and more"
        }
    }

    // MARK: what you were watching

    private var resume: WatchEntry? { model.visibleHistory.max { $0.updatedAt < $1.updatedAt } }

    private func recent(rows: Int) -> some View {
        let list = model.visibleHistory.sorted { $0.updatedAt > $1.updatedAt }.prefix(rows)
        return VStack(alignment: .leading, spacing: 6) {
            if !list.isEmpty {
                Text("Last watched").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.dim).padding(.leading, 4)
                ForEach(Array(list)) { e in recentRow(e) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recentRow(_ e: WatchEntry) -> some View {
        let ch = e.ref.kind == .live ? model.channel(for: e.ref) : nil
        let on = ch.flatMap { model.nowNext($0).0 }
        return Button { model.playEntry(e) } label: {
            HStack(spacing: 12) {
                Group {
                    if let n = ch?.number, n > 0 { Text("\(n)").monospacedDigit() } else { Image(systemName: ch == nil ? "film" : "tv") }
                }
                .font(.system(size: 16, weight: .bold)).foregroundColor(Theme.accentBright).lineLimit(1).minimumScaleFactor(0.6).frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    Text(on?.title ?? e.subtitle).font(.system(size: 13)).foregroundColor(Theme.dim)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 13)).foregroundColor(Theme.dim).padding(.trailing, 6)
            }
            .padding(.horizontal, 6).frame(height: 54)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panel.opacity(0.85)))
            .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("Watch \(e.title)")
    }
}

// MARK: the row of pictures

/// The row scrolls with the system's own scrolling, and each picture is only moved and scaled as it goes by:
/// nothing is laid out or drawn again on the way, so it keeps up with the screen.
final class BoxRow {
    fileprivate weak var view: BoxRowScroller?
    func move(by n: Int) { view?.go(to: (view?.place ?? 0) + n) }
}

private struct BoxRowView: UIViewRepresentable {
    let row: BoxRow
    let side: CGFloat
    let start: Int
    let moved: (Int) -> Void
    let open: (Int) -> Void

    func makeUIView(context: Context) -> BoxRowScroller { let v = BoxRowScroller(start); row.view = v; update(v); return v }
    func updateUIView(_ v: BoxRowScroller, context: Context) { update(v) }
    private func update(_ v: BoxRowScroller) { v.moved = moved; v.open = open; if v.side != side { v.side = side; v.setNeedsLayout() } }
}

private final class BoxTile: UIView {
    var press: (() -> Void)?
    let picture: LivingPictureView
    private let edge: MetalEdgeView
    /// Only the picture in the middle moves with the phone; the ones beside it stand still.
    var sway: CGFloat = 0 { didSet { picture.sway = sway; edge.sway = sway } }
    init(_ s: AppSection, _ radius: CGFloat) {
        picture = LivingPictureView(ClassicHome.picture(s)); edge = MetalEdgeView(radius, 1.5)
        super.init(frame: .zero)
        picture.plays = false; picture.sway = 0; edge.sway = 0
        picture.backgroundColor = .black
        picture.layer.cornerRadius = radius; picture.layer.cornerCurve = .continuous
        addSubview(picture); addSubview(edge)
        layer.shadowColor = UIColor(Theme.accent).cgColor; layer.shadowRadius = 24; layer.shadowOffset = CGSize(width: 0, height: 6)
        isAccessibilityElement = true; accessibilityLabel = s.title; accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = bounds; edge.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: picture.layer.cornerRadius).cgPath
    }
    override func accessibilityActivate() -> Bool { press?(); return true }
}

private final class BoxRowScroller: UIView, UIScrollViewDelegate {
    var side: CGFloat = 0
    var moved: (Int) -> Void = { _ in }
    var open: (Int) -> Void = { _ in }
    /// The place in the middle; the row starts far from both ends, so it never runs out.
    private(set) var place: Int
    private let scroll = UIScrollView()
    private var tiles: [BoxTile] = []
    private var laidOut = CGSize.zero
    private var laidSide: CGFloat = 0
    private var setting = false
    private let tick = UISelectionFeedbackGenerator()
    private var count: Int { ClassicHome.items.count }
    private var step: CGFloat { side * 0.86 }
    private var places: Int { count * 400 }

    init(_ start: Int) {
        let n = ClassicHome.items.count
        place = n * 200 + ((start % n) + n) % n
        super.init(frame: .zero)
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false; scroll.decelerationRate = .fast
        scroll.clipsToBounds = false; scroll.scrollsToTop = false; scroll.contentInsetAdjustmentBehavior = .never
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addSubview(scroll)
        #if DEBUG
        // For the filmed check: rest, then three pictures one way and back.
        if DemoMode.args.contains("-demoSwipe") {
            for (i, n) in [1, 1, 1, -1, -1, -1].enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 22 + Double(i) * 1.5) { [weak self] in if let self { self.go(to: self.place + n) } }
            }
        }
        #endif
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard side > 0, bounds.width > 0, bounds.size != laidOut || side != laidSide else { return }
        let here = place
        setting = true
        laidOut = bounds.size
        if side != laidSide {
            laidSide = side
            tiles.forEach { $0.removeFromSuperview() }
            tiles = ClassicHome.items.enumerated().map { k, s in
                let t = BoxTile(s, side * 0.13)
                t.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                t.press = { [weak self] in self.map { $0.choose($0.slot(k)) } }
                scroll.addSubview(t); return t
            }
        }
        scroll.frame = bounds
        scroll.contentSize = CGSize(width: CGFloat(places - 1) * step + bounds.width, height: bounds.height)
        scroll.contentOffset = CGPoint(x: CGFloat(here) * step, y: 0)
        setting = false
        arrange(); settle()
    }

    /// Every picture exists once; it stands at whichever of its places is nearest the middle.
    private func slot(_ k: Int) -> Int {
        let p = step > 0 ? scroll.contentOffset.x / step : 0
        return k + count * Int(((p - CGFloat(k)) / CGFloat(count)).rounded())
    }

    private func arrange() {
        guard step > 0, !setting else { return }
        let p = scroll.contentOffset.x / step, half = bounds.width / 2
        for (k, t) in tiles.enumerated() {
            let i = slot(k), d = CGFloat(i) - p, far = min(1, abs(d))
            t.isHidden = abs(d) * step > half + side
            t.center = CGPoint(x: CGFloat(i) * step + half + (d < 0 ? 1 : -1) * far * side * 0.03, y: bounds.midY)
            let z = 1 - 0.36 * far
            t.transform = CGAffineTransform(scaleX: z, y: z)
            t.alpha = 1 - 0.38 * far
            t.layer.zPosition = -abs(d)
            t.sway = 1 - far
            t.layer.shadowOpacity = Float(0.5 * (1 - far))
        }
        let n = max(0, min(places - 1, Int(p.rounded())))
        if n != place { place = n; if scroll.isDragging || scroll.isDecelerating { tick.selectionChanged() }; moved(n) }
    }

    /// Only the picture in the middle plays, once the row has come to rest.
    private func settle() { for (k, t) in tiles.enumerated() { t.picture.plays = slot(k) == place } }

    func go(to i: Int) {
        guard step > 0 else { return }
        scroll.setContentOffset(CGPoint(x: CGFloat(max(0, min(places - 1, i))) * step, y: 0), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func choose(_ i: Int) {
        if i != place { scroll.setContentOffset(CGPoint(x: CGFloat(i) * step, y: 0), animated: false) }
        open(i)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let x = g.location(in: scroll).x
        guard let k = tiles.indices.filter({ !tiles[$0].isHidden && tiles[$0].frame.contains(g.location(in: scroll)) }).min(by: { abs(tiles[$0].center.x - x) < abs(tiles[$1].center.x - x) }) else { return }
        choose(slot(k))
    }

    func scrollViewDidScroll(_ s: UIScrollView) { arrange() }
    func scrollViewWillEndDragging(_ s: UIScrollView, withVelocity v: CGPoint, targetContentOffset t: UnsafeMutablePointer<CGPoint>) {
        t.pointee.x = (t.pointee.x / step).rounded() * step
    }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate d: Bool) { if !d { settle() } }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { settle() }
    func scrollViewDidEndScrollingAnimation(_ s: UIScrollView) { settle() }
}

// MARK: Live TV

extension AppModel {

    /// The channel with a number: in the list being looked at first, then anywhere.
    func channel(numbered n: Int, in list: [Channel]) -> Channel? {
        let all = liveChannelsForPanel(nil)
        if let c = list.first(where: { $0.number == n }) ?? all.first(where: { $0.number == n }) { return c }
        let place = list.indices.contains(n - 1) ? list[n - 1] : nil
        return place?.number == 0 ? place : nil
    }
}

/// A numbered list with the picture beside it (or above it, on an upright phone).
/// The first tap plays a channel in the picture, the second fills the screen.
struct ClassicLive: View {
    @EnvironmentObject var model: AppModel
    @State private var picking = false
    @State private var typing = false
    @State private var shelf = ChannelShelf()
    private let favourites = "★ Favourites"
    private var group: String { model.lastGroup[.live] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                let groups = [favourites, AppModel.all] + lib.groups
                let channels = shelf.channels(lib, group) { filtered(lib) }
                GeometryReader { g in
                    let wide = g.size.width > 700 || g.size.width > g.size.height
                    if wide {
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 0) { categoryBar(groups, channels); list(channels) }
                            ScrollView(showsIndicators: false) {
                                ClassicPreview(channel: shown(channels), context: channels, width: min(620, g.size.width * 0.47))
                            }
                            .frame(width: min(620, g.size.width * 0.47))
                        }
                        .padding(.horizontal, 12).padding(.top, 8)
                    } else {
                        VStack(spacing: 0) {
                            ClassicPreview(channel: shown(channels), context: channels, width: g.size.width, square: true)
                            categoryBar(groups, channels).padding(.horizontal, 10)
                            list(channels).padding(.horizontal, 10)
                        }
                    }
                }
                #if DEBUG
                .onAppear { picking = DemoMode.value("-demoScreen") == "categories"; typing = DemoMode.value("-demoScreen")?.hasPrefix("keypad") == true }
                #endif
                .sheet(isPresented: $picking) {
                    ClassicCategories(groups: groups, selected: group) { g in model.lastGroup[.live] = g; picking = false }
                        .environmentObject(model)
                }
                .sheet(isPresented: $typing) {
                    ClassicKeypad(find: { model.channel(numbered: $0, in: channels) }) { c in typing = false; tune(c, channels) }
                }
            }
        }
    }

    private func filtered(_ lib: LiveLibrary) -> [Channel] {
        if group == AppModel.all { return lib.channels }
        if group == favourites { return lib.channels.filter { model.isFavourite($0.ref) } }
        return lib.channels.filter { $0.group == group }
    }

    private func shown(_ channels: [Channel]) -> Channel? {
        if model.player != nil, let c = model.liveShown.value?.channels.first(where: { $0.ref.key == model.nowPlayingKey }) { return c }
        // Playlists often start a category with a title made of signs, which isn't a channel.
        return channels.first { !$0.name.hasPrefix("#") } ?? channels.first
    }

    /// A typed number may be in another category, which then becomes the one on show.
    private func tune(_ c: Channel, _ channels: [Channel]) {
        var list = channels
        if !channels.contains(where: { $0.id == c.id }) {
            model.lastGroup[.live] = c.group
            list = model.liveChannelsForPanel(c.group)
        }
        model.playChannel(c, context: list)
        model.playerMini = true
    }

    private func categoryBar(_ groups: [String], _ channels: [Channel]) -> some View {
        let i = groups.firstIndex(of: group) ?? 1
        return HStack(spacing: 6) {
            square("chevron.left", "Previous category", i > 0) { model.lastGroup[.live] = groups[i - 1] }
            Button { picking = true } label: {
                HStack(spacing: 8) {
                    Text(group == AppModel.all ? "All channels" : group).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.75)
                    Text(channels.count.formatted()).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim).fixedSize()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.dim)
                }
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows every category")
            square("chevron.right", "Next category", i < groups.count - 1) { model.lastGroup[.live] = groups[i + 1] }
            square("circle.grid.3x3.fill", "Type a channel number", true) { typing = true }
        }
        .padding(.vertical, 4)
    }

    private func square(_ icon: String, _ label: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                .frame(width: 44, height: 40)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.panel2))
                .frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!on).opacity(on ? 1 : 0.35).accessibilityLabel(label)
    }

    @ViewBuilder private func list(_ channels: [Channel]) -> some View {
        if channels.isEmpty {
            MessageView(icon: "tv", title: group == favourites ? "No favourite channels yet" : "No channels here")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    ClassicList(channels: channels, stamp: "\(group)|\(channels.count)|\(channels.first?.id ?? "")|\(channels.last?.id ?? "")").equatable()
                    .padding(.bottom, 20)
                }
                .onAppear { if model.player != nil { proxy.scrollTo(model.nowPlayingKey, anchor: .center) } }
                .onChange(of: model.nowPlayingKey) { k in
                    // After a typed number the list may have only just changed category.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { withAnimation { proxy.scrollTo(k) } }
                }
            }
            .id(group)
        }
    }
}

/// The channels of the chosen category, kept between refreshes: playlists can have tens of thousands.
private final class ChannelShelf {
    private var key = ""
    private var kept: [Channel] = []
    func channels(_ lib: LiveLibrary, _ group: String, _ find: () -> [Channel]) -> [Channel] {
        // Favourites change as you go; every other category only with the playlist.
        let k = "\(group)|\(lib.channels.count)|\(lib.groups.count)|\(lib.channels.first?.id ?? "")|\(lib.channels.last?.id ?? "")"
        if group.hasPrefix("★") { return find() }
        if k != key { key = k; kept = find() }
        return kept
    }
}

/// The list itself. It is only gone through again when the channels in it change.
private struct ClassicList: View, Equatable {
    let channels: [Channel]
    let stamp: String
    static func == (a: Self, b: Self) -> Bool { a.stamp == b.stamp }
    var body: some View {
        LazyVStack(spacing: 2) {
            ForEach(Array(channels.enumerated()), id: \.element.ref.key) { i, c in
                ClassicRow(channel: c, number: c.number > 0 ? c.number : i + 1, context: channels)
            }
        }
    }
}

struct ClassicRow: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    let number: Int
    let context: [Channel]

    var body: some View {
        let playing = model.player != nil && model.nowPlayingKey == channel.ref.key
        let now = model.nowNext(channel).0
        Button {
            if playing { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { model.playerMini = false }; return }
            model.playChannel(channel, context: context)
            model.playerMini = true
        } label: {
            HStack(spacing: 10) {
                Text("\(number)").font(.system(size: 17, weight: .bold)).monospacedDigit().foregroundColor(playing ? .white : Theme.accentBright)
                    .lineLimit(1).minimumScaleFactor(0.6).frame(width: 48, alignment: .trailing)
                VStack(alignment: .leading, spacing: 1) {
                    Text(channel.name).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    if let now { Text(now.title).font(.system(size: 13)).foregroundColor(playing ? .white.opacity(0.85) : Theme.dim) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if model.isFavourite(channel.ref) { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundColor(playing ? .white : Theme.accentBright) }
                if channel.hasCatchup { Image(systemName: "clock.arrow.circlepath").font(.system(size: 12)).foregroundColor(playing ? .white : Theme.dim) }
            }
            .padding(.leading, 4).padding(.trailing, 12)
            .frame(minHeight: 50)
            .background {
                if playing { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.selected) }
                else { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.035)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { ChannelActions(model: model, channel: channel, context: context) }
        .accessibilityLabel("\(number), \(channel.name)")
        .accessibilityHint(playing ? "Fills the screen" : "")
        .accessibilityAddTraits(playing ? .isSelected : [])
    }
}

/// The picture, what's on now and what's next.
struct ClassicPreview: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel?
    let context: [Channel]
    let width: CGFloat
    /// Edge to edge, on an upright phone.
    var square = false

    var body: some View {
        let playing = channel != nil && model.player != nil && model.nowPlayingKey == channel!.ref.key
        VStack(alignment: .leading, spacing: 8) {
            Button { if let channel { model.playChannel(channel, context: context); model.playerMini = true } } label: {
                ZStack {
                    Color.black
                    if !playing {
                        LivingPicture(name: "lens").opacity(0.55)
                        if channel != nil {
                            Image(systemName: "play.fill").font(.system(size: 24, weight: .bold)).foregroundColor(.white).offset(x: 2)
                                .frame(width: 64, height: 64).background(Circle().fill(Color.black.opacity(0.6))).overlay(Circle().strokeBorder(Theme.metal, lineWidth: 1))
                        }
                    }
                }
                .frame(width: width, height: width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: square ? 0 : 12, style: .continuous))
                .overlay { if !square { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1) } }
            }
            .buttonStyle(.plain)
            .disabled(playing || channel == nil)
            .accessibilityLabel("Watch \(channel?.name ?? "")")
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { model.liveDock = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { model.liveDock = $0 }
                    .onDisappear { model.liveDock = nil }
            })
            if let channel { details(channel).padding(.horizontal, square ? 14 : 2) }
        }
    }

    @ViewBuilder private func details(_ ch: Channel) -> some View {
        let t = nowMs()
        let now = model.nowNext(ch, now: t).0
        let later = model.programmes(for: ch).filter { $0.start > t }.prefix(square ? 1 : 5)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(now?.title ?? ch.name).font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                    Text(now == nil ? ch.group : ch.name).font(.system(size: 13)).foregroundColor(Theme.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Button { model.toggleFavourite(ch) } label: {
                    Image(systemName: model.isFavourite(ch.ref) ? "heart.fill" : "heart").font(.system(size: 18, weight: .semibold))
                        .foregroundColor(model.isFavourite(ch.ref) ? Theme.accentBright : .white).frame(width: 44, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Favourite")
            }
            if let now { ClassicProgress(programme: now) }
            ForEach(Array(later)) { p in
                HStack(spacing: 10) {
                    Text(Fmt.clock(p.start, use24h: model.settings.use24h)).monospacedDigit().foregroundColor(Theme.dim).fixedSize()
                    Text(p.title).foregroundColor(Theme.muted).lineLimit(1)
                }
                .font(.system(size: 14))
            }
        }
    }
}

/// Start time, how far through, end time.
struct ClassicProgress: View {
    @EnvironmentObject var model: AppModel
    let programme: Programme
    var body: some View {
        HStack(spacing: 10) {
            Text(Fmt.clock(programme.start, use24h: model.settings.use24h)).fixedSize()
            GeometryReader { g in
                Capsule().fill(Color.white.opacity(0.16))
                    .overlay(alignment: .leading) { Capsule().fill(Theme.accentBright).frame(width: g.size.width * min(1, max(0, programme.progress(at: nowMs())))) }
            }
            .frame(height: 4)
            Text(Fmt.clock(programme.stop, use24h: model.settings.use24h)).fixedSize()
        }
        .font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.muted)
    }
}

/// Every category, one per line.
struct ClassicCategories: View {
    @EnvironmentObject var model: AppModel
    let groups: [String]
    let selected: String
    let pick: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(groups, id: \.self) { g in
                        let on = g == selected
                        Button { pick(g) } label: {
                            HStack {
                                Text(g == AppModel.all ? "All channels" : g).font(.system(size: 17, weight: on ? .bold : .medium)).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                if let n = model.groupCounts[.live]?[g] { Text(n.formatted()).font(.system(size: 14)).monospacedDigit().foregroundColor(on ? .white : Theme.dim) }
                            }
                            .padding(.horizontal, 16).frame(minHeight: 50)
                            .background { if on { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.selected) } }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(g)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    ParentalChip().padding(10)
                }
                .padding(.horizontal, 12).padding(.vertical, 20)
            }
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

/// Type a channel's number; its name shows as you type.
struct ClassicKeypad: View {
    @Environment(\.verticalSizeClass) private var height
    @State private var typed = ""
    let find: (Int) -> Channel?
    let go: (Channel) -> Void

    var body: some View {
        let match = Int(typed).flatMap(find)
        Group {
            if height == .compact {
                HStack(spacing: 40) { VStack(spacing: 14) { screen(match); watch(match) }.frame(maxWidth: 300); keys(44).frame(maxWidth: 300) }
            } else {
                VStack(spacing: 18) { screen(match); keys(58).frame(maxWidth: 340); watch(match).frame(maxWidth: 340) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.height(500)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private func screen(_ match: Channel?) -> some View {
        VStack(spacing: 4) {
            Text(typed.isEmpty ? "–" : typed).font(.system(size: 48, weight: .bold)).monospacedDigit().foregroundStyle(Theme.metalText)
            Text(match?.name ?? (typed.isEmpty ? "Type a channel number" : "No channel with this number"))
                .font(.system(size: 16, weight: .medium)).foregroundColor(match == nil ? Theme.dim : .white).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func keys(_ h: CGFloat) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(1..<10) { n in key("\(n)", h) }
            Color.clear.frame(height: h)
            key("0", h)
            Button { if !typed.isEmpty { typed.removeLast() } } label: { face(h) { Image(systemName: "delete.left") } }
                .buttonStyle(CardButtonStyle()).disabled(typed.isEmpty).accessibilityLabel("Delete")
        }
    }

    private func key(_ n: String, _ h: CGFloat) -> some View {
        Button { if typed.count < 6, !(typed.isEmpty && n == "0") { typed += n } } label: { face(h) { Text(n) } }.buttonStyle(CardButtonStyle())
    }

    private func face<V: View>(_ h: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        v().font(.system(size: 24, weight: .semibold)).foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: h)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel2))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
    }

    private func watch(_ match: Channel?) -> some View {
        Button { if let match { go(match) } } label: { Text("Watch").frame(maxWidth: .infinity) }
            .buttonStyle(PillButtonStyle(primary: true)).disabled(match == nil).opacity(match == nil ? 0.4 : 1)
    }
}

/// Along the bottom of a channel that fills the screen: number, name, what's on, what's next and the time.
struct ClassicInfoBar: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel?
    let title: String
    let wide: Bool

    var body: some View {
        let (now, next) = channel.map { model.nowNext($0) } ?? (nil, nil)
        HStack(alignment: .center, spacing: wide ? 18 : 12) {
            if let n = channel?.number, n > 0 {
                Text("\(n)").font(.system(size: wide ? 44 : 32, weight: .bold)).monospacedDigit().foregroundStyle(Theme.metalText).lineLimit(1).fixedSize()
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(title).font(.system(size: wide ? 20 : 17, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    Spacer(minLength: 0)
                    ClassicClock(size: wide ? 20 : 17)
                }
                if let now {
                    Text(now.title).font(.system(size: 15)).foregroundColor(Theme.muted).lineLimit(1)
                    ClassicProgress(programme: now)
                }
                if let next {
                    Text("Next at \(Fmt.clock(next.start, use24h: model.settings.use24h)): \(next.title)").font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.hex(0x0A0808, 0.88)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
    }
}
#endif
