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
                    ClassicBar(section: model.section).zIndex(1)
                    Group { if model.section == .live { ClassicLive() } else { SectionScreen(section: model.section) } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .background { if model.section == .home { StageBackdrop() } else { FilmBackground() } }
            .channelPages()
        }
        .id(model.section)
        .transition(.rackFocus)
        .animation(.easeOut(duration: 0.2), value: model.section)
    }
}

/// A dark stage with a few lights far behind, for the row of pictures to stand on.
struct StageBackdrop: View {
    var body: some View {
        ZStack {
            Theme.bgDeep
            LivingPicture(name: "stage", plays: false)
            FilmGrain(strength: 0.05)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The time, kept up to date.
struct ClassicClock: View {
    @EnvironmentObject var model: AppModel
    var size: CGFloat = 20
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { _ in
            Text(Fmt.clock(nowMs(), use24h: model.settings.use24h)).font(.wide(size, .semibold)).monospacedDigit()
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
            RoundGlass(icon: "square.grid.2x2.fill", label: "Main menu", size: 42) { model.channelPage = nil; model.section = .home }
                .padding(.leading, 14)
            SectionHeader(section: section)
            if room { ClassicClock(size: 17).padding(.trailing, 16) }
        }
        .frame(height: 56)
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
            let side = min(low ? g.size.height * 0.445 : g.size.height * 0.34, g.size.width * 0.58, 420)
            VStack(spacing: 0) {
                top(low)
                if !low {
                    OfflineNote().padding(.horizontal, 18).padding(.top, 12)
                    EndingNote().padding(.horizontal, 18).padding(.top, 12)
                    LandsNote().padding(.horizontal, 18).padding(.top, 12)
                }
                Spacer(minLength: 0)
                carousel(side, g.size.width, floor: side * (low ? 0.16 : 0.34))
                name.padding(.top, low ? 0 : 2)
                Spacer(minLength: 0)
                if low {
                    if let e = resume { ResumeStrip(line: e).padding(.horizontal, 16).padding(.bottom, 8).frame(maxWidth: 560) }
                } else {
                    recent(rows: max(1, min(5, Int((g.size.height * 0.52 - side) / 60)))).padding(.horizontal, 16).padding(.bottom, 14).frame(maxWidth: 700)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }

    private func top(_ low: Bool) -> some View {
        HStack(spacing: 10) {
            Image("logo").resizable().scaledToFit().frame(width: 38, height: 38).accessibilityHidden(true)
            if model.playlists.count > 1 { PlaylistSwitcher() } else { Wordmark(size: 20) }
            Spacer(minLength: 4)
            if low { EndingNote().lineLimit(2).padding(.trailing, 10) }
            VStack(alignment: .trailing, spacing: 0) {
                ClassicClock(size: low ? 24 : 30)
                if !low { Text(Date(), format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1).fixedSize() }
            }
        }
        .padding(.horizontal, 18).padding(.top, 8)
    }

    // MARK: the row of pictures

    private func carousel(_ side: CGFloat, _ width: CGFloat, floor: CGFloat) -> some View {
        BoxRowView(row: row, side: side, floor: floor, start: spot) { place in
            spot = place
            UserDefaults.standard.set(place, forKey: "classicSpot")
        } open: { model.section = Self.item($0) }
        .frame(width: width, height: side + floor)
    }

    /// The name of the picture in the middle, with an arrow each side.
    private var name: some View {
        let s = Self.item(spot)
        return HStack(spacing: 2) {
            arrow("chevron.left", "Previous") { row.move(by: -1) }
            VStack(spacing: 2) {
                Text(s.title).font(.wide(27, .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                Text(detail(s)).font(.system(size: 14.5)).monospacedDigit().foregroundColor(Theme.muted).lineLimit(1)
            }
            .frame(width: 230)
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
        func count(_ n: Int?, _ one: String, _ many: String, _ other: String) -> String { n.map { $0 > 0 ? counted($0, one, many) : other } ?? other }
        switch s {
        case .live: return count(model.liveShown.value.map { model.groupCounts[.live]?[AppModel.all] ?? $0.channels.count }, "channel", "channels", "Watch now")
        case .movies: return count(model.moviesShown.value?.movies.count, "movie", "movies", "Movies")
        case .series: return count(model.seriesShown.value?.series.count, "series", "series", "Box sets")
        case .guide: return "What's on now and next"
        case .catchup: return "Programmes you missed"
        case .favourites: return count(model.visibleFavourites.count, "saved", "saved", "Nothing saved yet")
        case .search: return "Channels, movies and series"
        case .downloads: return "Watch without internet"
        default: return "Playlists, layout and more"
        }
    }

    // MARK: what you were watching

    private var resume: GoingOn? { model.visibleHistory.max { $0.updatedAt < $1.updatedAt }.map(model.onwards) }

    private func recent(rows: Int) -> some View {
        let list = model.visibleHistory.sorted { $0.updatedAt > $1.updatedAt }.prefix(rows).map(model.onwards)
        return VStack(alignment: .leading, spacing: 9) {
            if !list.isEmpty {
                Text("Last watched").font(.wide(14, .semibold)).foregroundColor(Theme.dim).padding(.leading, 4).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 64) }
                        recentRow(e)
                    }
                }
                .glass(RoundedRectangle(cornerRadius: 20, style: .continuous), tint: Theme.hex(0x0E0B0C, 0.72))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recentRow(_ g: GoingOn) -> some View {
        let e = g.entry, live = e.ref.kind == .live
        let ch = live ? model.channel(for: e.ref) : nil
        let on = ch.flatMap { model.nowNext($0).0 }
        return Button { Knock.light(); model.playEntry(e) } label: {
            HStack(spacing: 12) {
                if live || e.ref.kind == .catchup { LogoPlate(url: e.image, name: e.title, size: 40) }
                else { RemoteImage(url: e.image, placeholder: "film").frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9.5, style: .continuous)) }
                VStack(alignment: .leading, spacing: 3) {
                    if live { ChannelName(name: e.title, size: 15.5) } else { Text(e.called.title).font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white) }
                    Text(on?.title ?? (live ? Tidy.group(e.subtitle).title : g.why == .begun ? e.called.detail : g.short)).font(.system(size: 13)).foregroundColor(g.why == .new ? Theme.accentBright : Theme.dim)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 12)).foregroundColor(Theme.dim).padding(.trailing, 8)
            }
            .padding(.horizontal, 11).frame(height: 57)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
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
    /// How much of the floor in front shows the pictures again.
    let floor: CGFloat
    let start: Int
    let moved: (Int) -> Void
    let open: (Int) -> Void

    func makeUIView(context: Context) -> BoxRowScroller { let v = BoxRowScroller(start); row.view = v; update(v); return v }
    func updateUIView(_ v: BoxRowScroller, context: Context) { update(v) }
    private func update(_ v: BoxRowScroller) { v.moved = moved; v.open = open; if v.side != side || v.floor != floor { v.side = side; v.floor = floor; v.setNeedsLayout() } }
}

private final class BoxTile: UIView {
    /// Draws the picture a second time, upside down, on the floor in front of it; a film plays there too.
    private final class Mirror: UIView { override class var layerClass: AnyClass { CAReplicatorLayer.self } }
    private let mirror = Mirror()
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
        addSubview(mirror); mirror.addSubview(picture); mirror.addSubview(edge)
        mirror.isUserInteractionEnabled = false
        layer.shadowColor = UIColor(Theme.accent).cgColor; layer.shadowRadius = 24; layer.shadowOffset = CGSize(width: 0, height: 6)
        isAccessibilityElement = true; accessibilityLabel = s.title; accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        mirror.frame = bounds; picture.frame = bounds; edge.frame = bounds
        let m = mirror.layer as! CAReplicatorLayer
        m.instanceCount = 2
        m.instanceTransform = CATransform3DScale(CATransform3DMakeTranslation(0, bounds.height + 5, 0), 1, -1, 1)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: picture.layer.cornerRadius).cgPath
    }
    override func accessibilityActivate() -> Bool { press?(); return true }
}

private final class BoxRowScroller: UIView, UIScrollViewDelegate {
    var side: CGFloat = 0
    var floor: CGFloat = 0
    private let fade = CAGradientLayer()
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
        layer.mask = fade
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
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // The glow round the middle picture may reach above the row; the floor fades into the dark.
        fade.frame = CGRect(x: 0, y: -60, width: bounds.width, height: bounds.height + 60)
        let edge = Double((side + 63) / (bounds.height + 60))
        fade.colors = [1, 1, 0.30, 0].map { UIColor(white: 0, alpha: $0).cgColor }
        fade.locations = [0, NSNumber(value: edge), NSNumber(value: min(1, edge + 0.004)), 1]
        CATransaction.commit()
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
        // One change for the whole row (see Stage.tell).
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let p = scroll.contentOffset.x / step, half = bounds.width / 2
        for (k, t) in tiles.enumerated() {
            let i = slot(k), d = CGFloat(i) - p, far = min(1, abs(d))
            t.isHidden = abs(d) * step > half + side
            let z = 1 - 0.36 * far
            // They all stand on the floor; those further back stand a little higher up.
            t.center = CGPoint(x: CGFloat(i) * step + half + (d < 0 ? 1 : -1) * far * side * 0.03, y: side - side * z / 2 - (1 - z) * side * 0.16)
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
    private func settle() {
        for (k, t) in tiles.enumerated() { t.picture.plays = slot(k) == place; if t.isHidden { t.picture.rest() } }
    }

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
    @StateObject private var shelf = Shelf<Channel>()
    @ObservedObject private var minute = Minute.shared
    @State private var picking = false
    @State private var typing = false
    private var group: String { model.lastGroup[.live] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                let groups = [AppModel.favouritesGroup, AppModel.all] + lib.groups
                let key = model.channelListKey(lib, group)
                GeometryReader { g in
                    let wide = g.size.width > 700 || g.size.width > g.size.height
                    if wide {
                        let w = min(640, g.size.width * 0.47)
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 0) { bar(groups).zIndex(1); list }
                            VStack(spacing: 14) {
                                LiveWindow(channel: shown, context: shelf.items, width: w, radius: 16)
                                if let c = shown { ScrollView(showsIndicators: false) { ChannelFacts(channel: c, later: 6).padding(.bottom, 20) } }
                            }
                            .frame(width: w).zIndex(-1)
                        }
                        .padding(.horizontal, 12).padding(.top, 8)
                    } else {
                        VStack(spacing: 0) {
                            LiveWindow(channel: shown, context: shelf.items, width: g.size.width, radius: 0)
                                .overlay(alignment: .bottom) { LinearGradient(colors: [.clear, Theme.hex(0xECE6E2, 0.35), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 0.8) }
                            if let c = shown { ChannelFacts(channel: c, later: 1, low: true).padding(.horizontal, 16).padding(.top, 13).padding(.bottom, 5) }
                            bar(groups).padding(.horizontal, 10).zIndex(1)
                            list.padding(.horizontal, 5)
                        }
                    }
                }
                .onAppear { model.fill(shelf, lib, group, key) }
                .onChange(of: key) { k in model.fill(shelf, lib, group, k) }
                #if DEBUG
                .onAppear { picking = DemoMode.current == "categories"; typing = DemoMode.current == "keypad" }
                #endif
                .sheet(isPresented: $picking) {
                    CategorySheet(groups: lib.groups, extra: [AppModel.favouritesGroup], selected: group, section: .live) { g in model.lastGroup[.live] = g; picking = false }
                        .environmentObject(model)
                }
                .sheet(isPresented: $typing) {
                    ClassicKeypad(find: { model.channel(numbered: $0, in: shelf.items) }) { c in typing = false; tune(c) }
                }
            }
        }
    }

    private var shown: Channel? {
        if model.player != nil, let c = model.nowPlayingChannel { return c }
        // Playlists often start a category with a title made of signs, which isn't a channel.
        return shelf.items.first { !Names.isHeading($0.name) } ?? shelf.items.first
    }

    /// A typed number may be in another category, which then becomes the one on show.
    private func tune(_ c: Channel) {
        var list = shelf.items
        if !list.contains(where: { $0.ref == c.ref }) {
            model.lastGroup[.live] = c.group
            list = model.liveChannelsForPanel(c.group)
        }
        model.playChannel(c, context: list)
        model.playerMini = true
    }

    private func bar(_ groups: [String]) -> some View {
        let i = groups.firstIndex(of: group) ?? 1
        return HStack(spacing: 7) {
            square("chevron.left", "Previous category", i > 0) { model.lastGroup[.live] = groups[i - 1] }
            CategoryButton(group: group, section: .live, count: group == AppModel.favouritesGroup ? shelf.items.count : model.groupCounts[.live]?[group] ?? shelf.items.count) { picking = true }
            square("chevron.right", "Next category", i < groups.count - 1) { model.lastGroup[.live] = groups[i + 1] }
            square("circle.grid.3x3.fill", "Type a channel number", true) { typing = true }
        }
        .padding(.vertical, 7)
    }

    private func square(_ icon: String, _ label: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { Knock.chosen(); action() } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Theme.lacquer)).overlay(Circle().strokeBorder(.white.opacity(0.13), lineWidth: 0.8))
                .contentShape(Circle())
        }
        .buttonStyle(CardButtonStyle()).disabled(!on).opacity(on ? 1 : 0.35).accessibilityLabel(label)
    }

    @ViewBuilder private var list: some View {
        let items = shelf.items
        if shelf.key.isEmpty {
            LoadingView(text: "Loading channels…")
        } else if items.isEmpty {
            if group == AppModel.favouritesGroup { MessageView(icon: "heart", title: "No favourite channels yet", text: "Hold a channel to add it.") }
            else { MessageView(icon: "tv", title: "No channels here") }
        } else {
            BigList(count: items.count, stamp: shelf.key, pulse: model.rowPulse(minute.now), height: 56,
                    tall: { Names.isHeading(items[$0].name) ? 42 : nil },
                    go: { model.placeOfPlaying(items) }, goKey: "\(shelf.key)|\(model.player == nil ? "" : model.nowPlayingKey)",
                    insets: UIEdgeInsets(top: 2 + SoftEdge.height, left: 0, bottom: 30, right: 0)) { i in
                if i < items.count { ClassicRow(model: model, channel: items[i], number: items[i].number > 0 ? items[i].number : i + 1, context: items, pulse: model.rowPulse(minute.now)) }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .softTop()
        }
    }
}

struct ClassicRow: View {
    let model: AppModel
    let channel: Channel
    let number: Int
    let context: [Channel]
    /// Changes when the row has to be drawn again: it reads the model without watching it.
    var pulse = ""

    var body: some View {
        if Names.isHeading(channel.name) {
            ChannelLine(model: model, channel: channel, context: context)
        } else {
            let playing = model.player != nil && model.nowPlayingKey == channel.ref.key
            let now = model.nowNext(channel).0
            Button { model.tapChannel(channel, context: context, beside: true) } label: {
                HStack(spacing: 13) {
                    Text(verbatim: "\(number)").font(.wide(14.5, .semibold)).monospacedDigit().foregroundStyle(playing ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.metalText))
                        .lineLimit(1).minimumScaleFactor(0.5).frame(width: 50, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 3) {
                        ChannelName(name: channel.name, size: 16, lines: 2, taken: 104 + (model.isFavourite(channel.ref) ? 26 : 0) + (channel.hasCatchup ? 28 : 0) + (playing ? 28 : 0))
                        let under = now?.title ?? Tidy.channel(channel.name).note
                        if !under.isEmpty { Text(under).font(.system(size: 13)).foregroundColor(playing ? Theme.muted : Theme.dim).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if model.isFavourite(channel.ref) { Image(systemName: "heart.fill").font(.system(size: 10.5)).foregroundColor(playing ? .white : Theme.accentBright).accessibilityLabel("Favourite") }
                    if channel.hasCatchup { Image(systemName: "clock.arrow.circlepath").font(.system(size: 12)).foregroundColor(Theme.dim).accessibilityLabel("Has catch-up") }
                    if playing { PlayingBars().frame(width: 15, height: 14) }
                }
                .padding(.leading, 7).padding(.trailing, 13)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { if playing { Chosen(radius: 13) } }
                .overlay(alignment: .bottom) { if !playing { Rectangle().fill(.white.opacity(0.05)).frame(height: 0.6).padding(.leading, 70) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            .padding(.horizontal, 4).padding(.vertical, 0.5)
            .contextMenu { ChannelActions(model: model, channel: channel, context: context) }
            .accessibilityLabel("\(number), \(channel.name)")
            .accessibilityHint(playing ? "Fills the screen" : "")
            .accessibilityAddTraits(playing ? .isSelected : [])
        }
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
        .sheetLook([.height(520)])
    }

    private func screen(_ match: Channel?) -> some View {
        VStack(spacing: 4) {
            Text(typed.isEmpty ? "–" : typed).font(.wide(48, .bold)).monospacedDigit().foregroundStyle(Theme.metalText)
            Text(match.map { Tidy.channel($0.name).title } ?? (typed.isEmpty ? "Type a channel number" : "No channel with this number"))
                .font(.system(size: 16, weight: .medium)).foregroundColor(match == nil ? Theme.dim : .white).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func keys(_ h: CGFloat) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(1..<10) { n in key("\(n)", h) }
            Color.clear.frame(height: h)
            key("0", h)
            Button { Knock.light(); if !typed.isEmpty { typed.removeLast() } } label: { face(h) { Image(systemName: "delete.left") } }
                .buttonStyle(CardButtonStyle()).disabled(typed.isEmpty).accessibilityLabel("Delete")
        }
    }

    private func key(_ n: String, _ h: CGFloat) -> some View {
        Button { Knock.light(); if typed.count < 6, !(typed.isEmpty && n == "0") { typed += n } } label: { face(h) { Text(n) } }.buttonStyle(CardButtonStyle())
    }

    private func face<V: View>(_ h: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        v().font(.wide(23, .semibold)).foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: h).lacquer(16)
    }

    private func watch(_ match: Channel?) -> some View {
        BigButton(icon: "play.fill", title: "Watch") { if let match { go(match) } }.disabled(match == nil).opacity(match == nil ? 0.4 : 1)
    }
}

/// Along the bottom of a channel that fills the screen: number, name, what's on, what's next and the time.
struct ClassicInfoBar: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let channel: Channel?
    let title: String
    let wide: Bool

    var body: some View {
        let (now, next) = channel.map { model.nowNext($0, now: minute.now) } ?? (nil, nil)
        HStack(alignment: .center, spacing: wide ? 20 : 14) {
            if let n = channel?.number, n > 0 {
                Text(verbatim: "\(n)").font(.wide(wide ? 40 : 28, .bold)).monospacedDigit().foregroundStyle(Theme.metalText).lineLimit(1).fixedSize()
            } else if let channel { LogoPlate(url: channel.logo, name: channel.name, size: wide ? 56 : 46) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    if let channel { ChannelName(name: channel.name, size: wide ? 19 : 17, weight: .bold, tags: 2) } else { Text(title).font(.system(size: 17, weight: .bold)).foregroundColor(.white).lineLimit(1) }
                    Spacer(minLength: 0)
                    ClassicClock(size: wide ? 18 : 15)
                }
                if let now {
                    Text(now.title).font(.system(size: 15)).foregroundColor(Theme.muted).lineLimit(1)
                    ProgrammeMeter(programme: now, now: minute.now, bright: true)
                }
                if let next { Text("Next at \(Fmt.clock(next.start, use24h: model.settings.use24h)): \(next.title)").font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1) }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous), tint: Theme.hex(0x0A0808, 0.66))
    }
}
