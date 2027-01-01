import SwiftUI
import UIKit

/// The TV guide as a wall chart: channels down the side, the evening from left to right, and a red line for now.
struct GuideScreen: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var shelf = Shelf<Channel>()
    @ObservedObject private var minute = Minute.shared
    @State private var picking = false
    @State private var chosen: GuidePick?
    @State private var away = false
    @StateObject private var board = GuideBoardHandle()
    private var group: String { model.lastGroup[.guide] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                switch model.epg {
                case .ready(let data) where data.isEmpty:
                    MessageView(icon: "calendar", title: "No TV guide", text: "Your provider doesn't send one with this playlist. You can add a guide link when you edit the playlist.",
                                actionTitle: "Playlists", action: { model.section = .playlists }, art: "guide")
                case .ready(let data): page(lib, data)
                case .failed(let m):
                    MessageView(icon: "calendar", title: "The TV guide didn't load", text: m, actionTitle: "Try again", action: { model.ensureEpg(force: true) }, art: "guide")
                default: LoadingView(text: "Loading the TV guide…")
                }
            }
            .onAppear { model.ensureEpg(); model.refreshReminders() }
        }
    }

    private func page(_ lib: LiveLibrary, _ data: EpgData) -> some View {
        let key = "\(model.channelListKey(lib, group))|\(model.epgStamp)"
        return GeometryReader { g in
            let rail: CGFloat = g.size.width > 880 ? 216 : 0
            HStack(spacing: 0) {
                if rail > 0 {
                    CategoryRail(groups: lib.groups, extra: [AppModel.favouritesGroup], selected: model.groupBinding(.guide), section: .guide, width: rail)
                }
                VStack(spacing: 0) {
                    if rail > 0 {
                        // One day needs no choosing.
                        if board.days.count > 1 { dayRow }
                    } else {
                        HStack(spacing: 10) {
                            CategoryButton(group: group, section: .guide) { picking = true }
                            dayMenu(data)
                        }
                        .padding(.horizontal, 12).padding(.bottom, 9)
                    }
                    chart(data, wide: g.size.width - rail > 560)
                        .overlay(alignment: .bottomTrailing) { if away && chosen == nil { nowButton } }
                        .overlay(alignment: .bottom) { card(low: g.size.height < 420) }
                }
            }
        }
        .onAppear { fill(lib, key) }
        .onChange(of: key) { k in chosen = nil; fill(lib, k) }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { _ in
            if let c = shelf.items.dropFirst().first, let p = model.nowNext(c).0 { chosen = GuidePick(channel: c, programme: p) }
        }
        #endif
        .sheet(isPresented: $picking) {
            CategorySheet(groups: lib.groups, extra: [AppModel.favouritesGroup], selected: group, section: .guide) { g in model.lastGroup[.guide] = g; picking = false }
                .environmentObject(model)
        }
    }

    private func fill(_ lib: LiveLibrary, _ key: String) {
        let g = group, all = lib.channels, match = model.epgMatch
        if g == AppModel.favouritesGroup {
            shelf.want(key, quick: model.favouriteChannels.filter { match[$0.id] != nil }) { [] }
            return
        }
        shelf.want(key) { all.filter { (g == AppModel.all || $0.isIn(g)) && match[$0.id] != nil && !Names.isHeading($0.name) } }
    }

    @ViewBuilder private func chart(_ data: EpgData, wide: Bool) -> some View {
        if shelf.key.isEmpty {
            LoadingView(text: "Loading the TV guide…")
        } else if shelf.items.isEmpty {
            MessageView(icon: "calendar", title: "No guide here", text: group == AppModel.favouritesGroup ? "Your favourite channels don't have a guide." : "The channels in this category don't have one.", art: "guide")
        } else {
            GuideBoard(handle: board, channels: shelf.items, stamp: "\(shelf.key)|\(model.epgStamp)", names: wide ? 164 : 62, use24h: model.settings.use24h,
                       now: minute.now, chosen: chosen, reminders: model.reminders, playing: model.player == nil ? "" : model.nowPlayingKey,
                       programmes: { model.programmes(for: $0) }, span: { model.guideSpan($0) }, away: { away = $0 }) { pick in
                Knock.light()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { chosen = pick }
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    /// With room for them, the days stand side by side; the lit one is the day the chart shows.
    private var dayRow: some View {
        let cal = Calendar.current
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(board.days, id: \.self) { d in
                    let on = cal.isDate(d, inSameDayAs: board.day), today = cal.isDateInToday(d)
                    Button { Knock.chosen(); if today { board.toNow() } else { board.move(toDay: d) } } label: {
                        Text(today ? "Today" : cal.isDateInTomorrow(d) ? "Tomorrow" : cal.isDateInYesterday(d) ? "Yesterday" : d.formatted(.dateTime.weekday(.abbreviated).day()))
                            .font(.system(size: 14.5, weight: on ? .semibold : .medium)).foregroundColor(on ? .white : Theme.muted)
                            .padding(.horizontal, 17).frame(height: 38)
                            .background {
                                if on { Chosen(radius: 19, light: false) }
                                else { Capsule().fill(Theme.lacquer).overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.8)) }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityLabel(d.formatted(.dateTime.weekday(.wide).day().month(.wide))).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12).padding(.top, 2)
        }
        .frame(height: 51, alignment: .top)
    }

    /// The same time on another day.
    private func dayMenu(_ data: EpgData) -> some View {
        Menu {
            Button { board.toNow() } label: { Label("Now", systemImage: "clock") }
            ForEach(-1..<8) { d in
                let day = Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()
                if d != 0, board.covers(day) { Button(name(d, day)) { board.move(toDay: day) } }
            }
        } label: {
            Image(systemName: "calendar.badge.clock").font(.system(size: 16, weight: .medium)).foregroundColor(.white)
                .frame(width: 46, height: 42).background(Capsule().fill(Theme.lacquer)).overlay(Capsule().strokeBorder(Theme.metal, lineWidth: 0.8))
        }
        .accessibilityLabel("Another day")
    }

    private func name(_ d: Int, _ day: Date) -> String {
        d == -1 ? "Yesterday" : d == 1 ? "Tomorrow" : day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var nowButton: some View {
        Button { Knock.light(); board.toNow() } label: {
            HStack(spacing: 7) { Circle().fill(Theme.accentBright).frame(width: 7, height: 7); Text("Now").font(.system(size: 15, weight: .semibold)) }
                .foregroundColor(.white).padding(.horizontal, 17).frame(height: 42)
        }
        .buttonStyle(.plain).glass(Capsule())
        .padding(16).transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    @ViewBuilder private func card(low: Bool) -> some View {
        if let c = chosen {
            GuideCard(pick: c, low: low) { withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) { chosen = nil } }
                .id(c)
                .padding(.horizontal, 10).padding(.bottom, 10)
                .frame(maxWidth: 560)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// A programme on a channel.
struct GuidePick: Hashable {
    let channel: Channel
    let programme: Programme
    static func == (a: Self, b: Self) -> Bool { a.channel.ref == b.channel.ref && a.programme.start == b.programme.start }
    func hash(into h: inout Hasher) { h.combine(channel.ref.id); h.combine(programme.start) }
}

/// The chosen programme, and what can be done with it.
struct GuideCard: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let pick: GuidePick
    var low = false
    let close: () -> Void
    @State private var pull: CGFloat = 0

    var body: some View {
        let ch = pick.channel, p = pick.programme, now = minute.now
        let on = p.isOn(at: now), future = p.start > now
        let again = !on && !future && ch.hasCatchup && Catchup.isWatchable(p, days: ch.catchupDays, now: now, trustArchiveFlag: false)
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                LogoPlate(url: ch.logo, name: ch.name, size: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.title).font(.wide(16.5, .bold)).foregroundColor(.white).lineLimit(2)
                    ChannelName(name: ch.name, size: 13.5, weight: .medium)
                    Text("\(future && p.start - now > 14 * 3_600_000 ? Fmt.dayTime(p.start, use24h: model.settings.use24h) : Fmt.clock(p.start, use24h: model.settings.use24h)) to \(Fmt.clock(p.stop, use24h: model.settings.use24h))")
                        .font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim)
                }
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.dim).frame(width: 40, height: 40).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Close").offset(x: 8, y: -8)
            }
            if on { Meter(value: p.progress(at: now), lit: true, height: 3.5) }
            if !p.description.isBlank {
                Text(p.description).font(.system(size: 14)).foregroundColor(Theme.muted).lineSpacing(2).lineLimit(low ? 2 : 5).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if on {
                    BigButton(icon: "play.fill", title: "Watch") { model.playChannel(ch, context: model.liveChannelsForPanel(ch.group)) }
                } else if again {
                    BigButton(icon: "play.fill", title: "Watch again") { model.playCatchup(ch, p) }
                } else if future {
                    let set = model.hasReminder(ch, p)
                    BigButton(icon: set ? "bell.fill" : "bell", title: set ? "Reminder set" : "Remind me") { model.toggleReminder(ch, p) }
                } else {
                    BigButton(icon: "play.fill", title: "Watch the channel") { model.playChannel(ch, context: model.liveChannelsForPanel(ch.group)) }
                }
                RoundGlass(icon: "calendar", label: "Everything on this channel", size: 50) { model.channelPage = .init(channel: ch, catchup: false) }
                RoundGlass(icon: model.isFavourite(ch.ref) ? "heart.fill" : "heart", label: "Favourite", size: 50, on: model.isFavourite(ch.ref)) { model.toggleFavourite(ch) }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.lacquer))
        .overlay { MetalEdge(radius: 26) }
        .shadow(color: .black.opacity(0.7), radius: 26, y: 10)
        .offset(y: max(0, pull))
        .gesture(DragGesture(minimumDistance: 12).onChanged { pull = $0.translation.height }.onEnded { v in
            if v.predictedEndTranslation.height > 110 { close() } else { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { pull = 0 } }
        })
    }
}

// MARK: the chart

@MainActor final class GuideBoardHandle: ObservableObject {
    fileprivate weak var view: GuideBoardView?
    /// The days the guide has, and the one at the left edge of the chart.
    @Published fileprivate(set) var days: [Date] = []
    @Published fileprivate(set) var day = Date()
    func toNow() { view?.toNow(animated: true) }
    func move(toDay d: Date) { view?.move(toDay: d) }
    func covers(_ d: Date) -> Bool { view?.covers(d) ?? false }
}

private struct GuideBoard: UIViewRepresentable {
    let handle: GuideBoardHandle
    let channels: [Channel]
    let stamp: String
    let names: CGFloat
    let use24h: Bool
    let now: Int
    let chosen: GuidePick?
    let reminders: Set<String>
    let playing: String
    let programmes: (Channel) -> [Programme]
    let span: (Channel) -> (from: Int, to: Int)?
    let away: (Bool) -> Void
    let pick: (GuidePick) -> Void

    func makeUIView(context: Context) -> GuideBoardView { let v = GuideBoardView(); handle.view = v; feed(v); return v }
    func updateUIView(_ v: GuideBoardView, context: Context) { feed(v) }
    private func feed(_ v: GuideBoardView) {
        v.programmes = programmes; v.guideSpan = span; v.pick = pick; v.away = away
        v.told = { [weak handle] days, day in
            // Not while the page is being worked out.
            DispatchQueue.main.async { if let h = handle { if h.days != days { h.days = days }; if h.day != day { h.day = day } } }
        }
        v.show(channels, stamp: stamp, names: names, use24h: use24h, now: now, chosen: chosen, reminders: reminders, playing: playing)
    }
}

/// Only what's on the screen exists: cells are handed on as they leave it, so sixty channels or sixty
/// thousand scroll the same.
final class GuideBoardView: UIView, UIScrollViewDelegate {
    var programmes: (Channel) -> [Programme] = { _ in [] }
    var guideSpan: (Channel) -> (from: Int, to: Int)? = { _ in nil }
    var pick: (GuidePick) -> Void = { _ in }
    var away: (Bool) -> Void = { _ in }
    var told: ([Date], Date) -> Void = { _, _ in }
    private var days: [Date] = [], day = 0
    /// Noon of the day that was asked for, until the chart is moved by hand.
    private var asked: Int?

    private struct Key: Hashable { let row: Int, start: Int }
    private let row: CGFloat = 62, ruler: CGFloat = 34
    private var perMinute: CGFloat = 4.2
    private let scroll = UIScrollView(), side = UIView(), top = UIView()
    private let nowLine = UIView(), nowTag = UILabel(), corner = UILabel()
    private var channels: [Channel] = []
    private var stamp = "", names: CGFloat = 62, use24h = true, now = nowMs(), chosen: GuidePick?, reminders: Set<String> = [], playing = ""
    private var start = 0, end = 0
    private var cells: [Key: GuideCell] = [:], spare: [GuideCell] = []
    private var labels: [Int: GuideNameCell] = [:], spareLabels: [GuideNameCell] = []
    private var times: [Int: UILabel] = [:], spareTimes: [UILabel] = []
    private var rows: [Int: [Programme]] = [:]
    private var placed = false, isAway = false, pinchFrom: CGFloat = 0

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        scroll.delegate = self; scroll.isDirectionalLockEnabled = true; scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsHorizontalScrollIndicator = false; scroll.indicatorStyle = .white; scroll.alwaysBounceVertical = true; scroll.scrollsToTop = true
        addSubview(scroll)
        // Light enough to read the programmes through.
        nowLine.backgroundColor = UIColor(Theme.hex(0xFF5A60, 0.72)); nowLine.isUserInteractionEnabled = false
        nowLine.layer.shadowColor = UIColor(Theme.accentBright).cgColor; nowLine.layer.shadowOpacity = 0.7; nowLine.layer.shadowRadius = 4; nowLine.layer.shadowOffset = .zero
        nowLine.layer.zPosition = 10
        scroll.addSubview(nowLine)
        for v in [side, top] { v.clipsToBounds = true; v.isUserInteractionEnabled = false; v.backgroundColor = UIColor(Theme.hex(0x0B090A)); addSubview(v) }
        nowTag.backgroundColor = UIColor(Theme.accent); nowTag.textColor = .white; nowTag.textAlignment = .center
        nowTag.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .bold); nowTag.layer.cornerRadius = 9; nowTag.clipsToBounds = true; nowTag.layer.zPosition = 5
        top.addSubview(nowTag)
        corner.font = .systemFont(ofSize: 12, weight: .semibold); corner.textColor = UIColor(Theme.dim); corner.textAlignment = .center
        corner.backgroundColor = UIColor(Theme.hex(0x0B090A)); corner.adjustsFontSizeToFitWidth = true; corner.minimumScaleFactor = 0.7
        addSubview(corner)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        scroll.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: what it shows

    func show(_ list: [Channel], stamp s: String, names n: CGFloat, use24h h: Bool, now t: Int, chosen c: GuidePick?, reminders r: Set<String>, playing p: String) {
        let fresh = s != stamp, redraw = fresh || n != names || h != use24h || t != now || c != chosen || r != reminders || p != playing
        channels = list; use24h = h; now = t; chosen = c; reminders = r; playing = p
        if n != names { names = n; setNeedsLayout() }
        if fresh {
            stamp = s; rows = [:]
            span()
            clear()
            if placed { scroll.contentOffset.y = 0; measure() }
        }
        if redraw, placed { arrange(again: true) }
    }

    /// From yesterday, or as far back as the guide goes, to a week ahead.
    private func span() {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        var first = Int.max, last = 0
        for c in channels.prefix(2_000) {
            guard let s = guideSpan(c) else { continue }
            first = min(first, s.from); last = max(last, s.to)
        }
        let from = Int((cal.date(byAdding: .day, value: -7, to: today) ?? today).timeIntervalSince1970 * 1000)
        let to = Int((cal.date(byAdding: .day, value: 8, to: today) ?? today).timeIntervalSince1970 * 1000)
        let half = 30 * 60_000
        start = max(from, min(first, now - half)) / half * half
        end = max(now + 6 * 3_600_000, min(to, last))
        days = (-7..<9).compactMap { cal.date(byAdding: .day, value: $0, to: today) }.filter {
            let a = Int($0.timeIntervalSince1970 * 1000); return a + 86_400_000 > start && a < end
        }
        day = 0
    }

    func covers(_ d: Date) -> Bool {
        let t = Int(d.timeIntervalSince1970 * 1000)
        return t > start && t < end
    }

    private func x(_ t: Int) -> CGFloat { CGFloat(t - start) / 60_000 * perMinute }
    /// The time at the left edge, beside the names.
    private var edge: Int { start + Int((scroll.contentOffset.x + names) / perMinute * 60_000) }

    private func measure() {
        scroll.contentInset = UIEdgeInsets(top: 0, left: names, bottom: 90, right: 0)
        scroll.contentSize = CGSize(width: x(end), height: CGFloat(channels.count) * row)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let was = placed ? edge : 0
        scroll.frame = CGRect(x: 0, y: ruler, width: bounds.width, height: bounds.height - ruler)
        side.frame = CGRect(x: 0, y: ruler, width: names, height: bounds.height - ruler)
        top.frame = CGRect(x: 0, y: 0, width: bounds.width, height: ruler)
        corner.frame = CGRect(x: 0, y: 0, width: names, height: ruler)
        measure()
        if placed { scroll.contentOffset.x = x(was) - names } else { placed = true; toNow(animated: false) }
        arrange(again: true)
    }

    func toNow(animated: Bool) {
        let half = 30 * 60_000
        let left = (now - 6 * 60_000) / half * half
        asked = nil
        go(to: left, animated: animated)
    }

    func move(toDay d: Date) {
        let cal = Calendar.current, to = cal.startOfDay(for: d)
        let days = cal.dateComponents([.day], from: day > 0 ? Date(timeIntervalSince1970: Double(day) / 1000) : cal.startOfDay(for: Date()), to: to).day ?? 0
        asked = Int(to.timeIntervalSince1970 * 1000) + 43_200_000
        let t = cal.date(byAdding: .day, value: days, to: Date(timeIntervalSince1970: Double(edge) / 1000)) ?? d
        go(to: Int(t.timeIntervalSince1970 * 1000), animated: true)
    }

    private func go(to t: Int, animated: Bool) {
        let most = max(-names, scroll.contentSize.width - scroll.bounds.width)
        scroll.setContentOffset(CGPoint(x: min(most, max(-names, x(t) - names)), y: scroll.contentOffset.y), animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: laying out what's in sight

    func scrollViewDidScroll(_ s: UIScrollView) { arrange(again: false) }
    func scrollViewWillBeginDragging(_ s: UIScrollView) { asked = nil }

    private func clear() {
        for c in cells.values { c.removeFromSuperview(); spare.append(c) }
        for c in labels.values { c.removeFromSuperview(); spareLabels.append(c) }
        cells = [:]; labels = [:]
    }

    private func arrange(again: Bool) {
        guard placed, end > start, scroll.bounds.width > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let o = scroll.contentOffset, seen = scroll.bounds.size
        let left = o.x + names
        let t0 = start + Int(left / perMinute * 60_000), t1 = start + Int((o.x + seen.width) / perMinute * 60_000)
        let r0 = max(0, Int(o.y / row)), r1 = min(channels.count - 1, Int((o.y + seen.height) / row))

        var keep = Set<Key>()
        if r0 <= r1 {
            for r in r0...r1 {
                let list: [Programme]
                if let l = rows[r] { list = l } else { list = programmes(channels[r]); rows[r] = list }
                var lo = 0, hi = list.count
                while lo < hi { let m = (lo + hi) / 2; if list[m].stop > t0 { hi = m } else { lo = m + 1 } }
                while lo < list.count, list[lo].start < t1 {
                    let p = list[lo]; lo += 1
                    guard p.stop > p.start else { continue }
                    let k = Key(row: r, start: p.start)
                    guard keep.insert(k).inserted else { continue }
                    let a = x(max(p.start, start)), w = x(p.stop) - a
                    var fresh = false
                    let c: GuideCell
                    if let have = cells[k] { c = have } else {
                        c = spare.popLast() ?? GuideCell()
                        cells[k] = c; scroll.insertSubview(c, at: 0); fresh = true
                    }
                    let f = CGRect(x: a + 1, y: CGFloat(r) * row + 2, width: max(3, w - 2), height: row - 4)
                    if c.frame != f { c.frame = f }
                    if fresh || again {
                        let picked = chosen.map { $0.programme.start == p.start && $0.channel.ref == channels[r].ref } ?? false
                        c.fill(p, now: now, use24h: use24h, picked: picked, bell: !reminders.isEmpty && reminders.contains("remind|\(channels[r].id)|\(p.start)"))
                    }
                    c.stick(max(0, left - f.minX))
                }
            }
        }
        for (k, c) in cells where !keep.contains(k) { c.removeFromSuperview(); spare.append(c); cells[k] = nil }
        if rows.count > 200 { rows = rows.filter { $0.key >= r0 - 20 && $0.key <= r1 + 20 } }

        // the channels
        for (r, c) in labels where r < r0 || r > r1 { c.removeFromSuperview(); spareLabels.append(c); labels[r] = nil }
        if r0 <= r1 {
            for r in r0...r1 {
                var fresh = false
                let c: GuideNameCell
                if let have = labels[r] { c = have } else { c = spareLabels.popLast() ?? GuideNameCell(); labels[r] = c; side.addSubview(c); fresh = true }
                c.frame = CGRect(x: 0, y: CGFloat(r) * row - o.y, width: names, height: row)
                if fresh || again { c.fill(channels[r], playing: !playing.isEmpty && playing == channels[r].ref.key) }
            }
        }

        // the times
        let half = 30 * 60_000
        var m = t0 / half * half, wanted = Set<Int>()
        while m < t1 {
            wanted.insert(m)
            let l: UILabel
            if let have = times[m] { l = have } else {
                l = spareTimes.popLast() ?? { let n = UILabel(); n.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium); return n }()
                times[m] = l; top.insertSubview(l, at: 0)
                l.text = Fmt.clock(m, use24h: use24h); l.textColor = UIColor(m % (2 * half) == 0 ? Theme.muted : Theme.dim); l.sizeToFit()
            }
            l.frame.origin = CGPoint(x: x(m) - o.x + 3, y: (ruler - l.bounds.height) / 2)
            m += half
        }
        for (k, l) in times where !wanted.contains(k) { l.removeFromSuperview(); spareTimes.append(l); times[k] = nil }

        // which day this is
        let moment = GuideDay.moment(from: t0, to: t1, now: now, asked: asked)
        if moment < day || moment >= day + 86_400_000 {
            let d = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: Double(moment) / 1000))
            day = Int(d.timeIntervalSince1970 * 1000); told(days, d)
        }
        let name = Calendar.current.isDateInToday(Date(timeIntervalSince1970: Double(moment) / 1000)) ? "Today" : Fmt.format(moment, names > 100 ? "EEEE d" : "EEE d")
        if corner.text != name { corner.text = name }

        // now
        let nx = x(now)
        nowLine.frame = CGRect(x: nx - 0.6, y: o.y, width: 1.2, height: seen.height)
        nowLine.layer.shadowPath = CGPath(rect: nowLine.bounds, transform: nil)
        nowTag.text = Fmt.clock(now, use24h: use24h)
        let tag = nowTag.sizeThatFits(CGSize(width: 90, height: 18)).width + 14
        nowTag.frame = CGRect(x: nx - o.x - tag / 2, y: (ruler - 18) / 2, width: tag, height: 18)
        let gone = nx < left - 4 || nx > o.x + seen.width
        nowTag.isHidden = nx - tag / 2 < left - tag * 0.6
        // The time now covers the half hour it stands on.
        let mine = nowTag.frame.insetBy(dx: -5, dy: 0)
        for l in times.values { l.alpha = !nowTag.isHidden && l.frame.intersects(mine) ? 0 : 1 }
        if gone != isAway { isAway = gone; DispatchQueue.main.async { [weak self] in withAnimation(.easeOut(duration: 0.2)) { self?.away(gone) } } }
    }

    // MARK: touches

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: scroll), r = Int(p.y / row)
        guard p.y >= 0, channels.indices.contains(r) else { return }
        let list = rows[r] ?? programmes(channels[r])
        // A tap on the channel itself is about what it's showing now.
        let t = p.x < scroll.contentOffset.x + names ? now : start + Int(p.x / perMinute * 60_000)
        if let hit = list.first(where: { $0.start <= t && $0.stop > t }) ?? (t == now ? list.first { $0.start > now } : nil) { pick(GuidePick(channel: channels[r], programme: hit)) }
    }

    /// Two fingers show more hours, or fewer.
    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        if g.state == .began { pinchFrom = perMinute }
        guard g.state == .changed else { return }
        let at = g.location(in: self).x
        let t = (scroll.contentOffset.x + at) / perMinute
        let want = min(10, max(1.8, pinchFrom * g.scale))
        guard abs(want - perMinute) > 0.02 else { return }
        perMinute = want
        measure()
        scroll.contentOffset.x = min(max(-names, t * want - at), max(-names, scroll.contentSize.width - scroll.bounds.width))
        arrange(again: false)
    }
}

/// One programme.
private final class GuideCell: UIView {
    private let title = UILabel(), time = UILabel(), bell = UIImageView(image: UIImage(systemName: "bell.fill"))
    private var shift: CGFloat = 0
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false; clipsToBounds = true
        layer.cornerRadius = 9; layer.cornerCurve = .continuous; layer.borderWidth = 0.7
        title.font = .systemFont(ofSize: 14, weight: .semibold); time.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        bell.tintColor = UIColor(Theme.accentBright); bell.contentMode = .scaleAspectFit
        addSubview(title); addSubview(time); addSubview(bell)
        isAccessibilityElement = true; accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill(_ p: Programme, now: Int, use24h: Bool, picked: Bool, bell on: Bool) {
        let airing = p.isOn(at: now), past = p.stop <= now
        title.text = p.title; time.text = "\(Fmt.clock(p.start, use24h: use24h)) – \(Fmt.clock(p.stop, use24h: use24h))"
        accessibilityLabel = "\(p.title), \(time.text ?? "")"
        bell.isHidden = !on
        backgroundColor = UIColor(picked ? Theme.hex(0x7A1424) : airing ? Theme.hex(0x2C2124) : past ? Theme.hex(0x0E0C0D) : Theme.hex(0x181415))
        layer.borderColor = UIColor(picked ? Theme.hex(0xFFB4B0, 0.55) : airing ? Theme.hex(0xECE6E2, 0.30) : Theme.hex(0xECE6E2, 0.08)).cgColor
        title.textColor = past ? UIColor(Theme.dim) : .white
        time.textColor = UIColor(picked || airing ? Theme.muted : Theme.dim).withAlphaComponent(past ? 0.7 : 1)
        place()
    }
    /// The words stay beside the channels while their programme slides under them.
    func stick(_ v: CGFloat) { if v != shift { shift = v; place() } }
    override func layoutSubviews() { super.layoutSubviews(); place() }
    private func place() {
        let a = min(shift, max(0, bounds.width - 40)) + 10, w = bounds.width - a - 8
        let show = w > 14
        title.isHidden = !show; time.isHidden = w < 60
        guard show else { return }
        let mid = time.isHidden ? bounds.midY - 9 : bounds.midY - 17
        let room = bell.isHidden ? w : max(0, w - 18)
        title.frame = CGRect(x: a, y: mid, width: room, height: 18); time.frame = CGRect(x: a, y: bounds.midY + 3, width: w, height: 15)
        if !bell.isHidden { bell.frame = CGRect(x: bounds.width - 22, y: 8, width: 13, height: 13) }
    }
}

/// A channel at the side of the chart.
private final class GuideNameCell: UIView {
    private let plate = UIView(), logo = UIImageView(), letters = UILabel(), name = UILabel(), light = UIView()
    private var url = "", job: Task<Void, Never>?, roomy: Bool?
    init() {
        super.init(frame: .zero)
        plate.backgroundColor = UIColor(Theme.hex(0x171416)); plate.layer.cornerRadius = 11; plate.layer.cornerCurve = .continuous
        plate.layer.borderWidth = 0.8; plate.layer.borderColor = UIColor(white: 1, alpha: 0.10).cgColor
        logo.contentMode = .scaleAspectFit
        letters.font = UIFont.systemFont(ofSize: 13, weight: .bold, width: .expanded); letters.textColor = UIColor(Theme.muted); letters.textAlignment = .center
        letters.adjustsFontSizeToFitWidth = true; letters.minimumScaleFactor = 0.6
        name.numberOfLines = 2; name.lineBreakMode = .byTruncatingMiddle; name.allowsDefaultTighteningForTruncation = true
        light.backgroundColor = UIColor(Theme.accentBright); light.layer.cornerRadius = 1.5
        light.layer.shadowColor = UIColor(Theme.accentBright).cgColor; light.layer.shadowOpacity = 1; light.layer.shadowRadius = 5; light.layer.shadowOffset = .zero
        for v in [plate, letters, logo, name, light] { addSubview(v) }
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill(_ c: Channel, playing: Bool) {
        light.isHidden = !playing
        let t = Tidy.channel(c.name).title
        name.text = t; accessibilityLabel = t; letters.text = Tidy.monogram(t)
        guard c.logo != url || logo.image == nil else { return }
        url = c.logo; job?.cancel(); logo.image = nil; letters.isHidden = false
        guard XtreamUrls.hasScheme(url) else { return }
        let k = window?.screen.scale ?? 3, px = CGSize(width: 36 * k, height: 36 * k), u = url
        if let i = Darkroom.shared.finished(u, px: px, fit: true) { logo.image = i; letters.isHidden = true; return }
        job = Task { [weak self] in
            let i = await Darkroom.shared.picture(u, px: px, fit: true)
            guard !Task.isCancelled, let self, self.url == u, let i else { return }
            self.logo.image = i; self.letters.isHidden = true
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        // Beside the logo where there's room, small under it on a phone: SPORT 1 to SPORT 5 often share one logo.
        let wide = bounds.width > 100, s: CGFloat = wide ? 44 : 30, y = wide ? (bounds.height - s) / 2 : 4
        if roomy != wide {
            roomy = wide
            name.font = .systemFont(ofSize: wide ? 13.5 : 9.5, weight: .semibold); name.textColor = wide ? .white : UIColor(Theme.muted); name.textAlignment = wide ? .natural : .center
            plate.layer.cornerRadius = wide ? 11 : 8
        }
        plate.frame = CGRect(x: wide ? 10 : (bounds.width - s) / 2, y: y, width: s, height: s)
        logo.frame = plate.frame.insetBy(dx: wide ? 4 : 3, dy: wide ? 4 : 3); letters.frame = plate.frame.insetBy(dx: 3, dy: 3)
        name.frame = wide ? CGRect(x: plate.frame.maxX + 9, y: 0, width: bounds.width - plate.frame.maxX - 15, height: bounds.height)
            : CGRect(x: 2, y: plate.frame.maxY + 1, width: bounds.width - 4, height: bounds.height - plate.frame.maxY - 3)
        light.frame = CGRect(x: 0, y: bounds.height / 2 - 15, width: 3, height: 30)
    }
}
