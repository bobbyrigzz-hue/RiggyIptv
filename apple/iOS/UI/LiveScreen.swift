import SwiftUI

/// Live TV: categories, channels and, where there's room, the picture.
struct LiveScreen: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var shelf = Shelf<Channel>()
    @ObservedObject private var minute = Minute.shared
    private var group: String { model.lastGroup[.live] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                let key = model.channelListKey(lib, group)
                GeometryReader { g in
                    let rail: CGFloat = g.size.width > 900 ? 232 : g.size.width > 600 ? 178 : 104
                    let room = g.size.width - rail
                    let beside = room > 430
                    let pane = min(420, room * 0.48)
                    // On an upright phone the small player stands above the list instead of floating over it.
                    let docked = !beside && model.player != nil && model.playerMini && model.nowPlayingChannel != nil
                    HStack(alignment: .top, spacing: 0) {
                        CategoryRail(groups: lib.groups, extra: [AppModel.favouritesGroup], selected: model.groupBinding(.live), section: .live, width: rail).zIndex(1)
                        VStack(spacing: 6) {
                            if docked { LiveWindow(channel: shown, context: shelf.items, width: room - 14, radius: 15).padding(.top, 4).zIndex(-1) }
                            content(beside: beside || docked, dots: !beside && room > 300 || beside && room - pane > 300)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if beside, !shelf.items.isEmpty {
                            LivePane(channel: shown, context: shelf.items, width: pane).frame(width: pane, alignment: .leading).padding(.trailing, 12).zIndex(-1)
                        }
                    }
                }
                .onAppear { model.fill(shelf, lib, group, key) }
                .onChange(of: key) { k in model.fill(shelf, lib, group, k) }
            }
        }
    }

    /// The channel in the picture: the one playing, or the first of the list.
    private var shown: Channel? {
        if model.player != nil, let c = model.nowPlayingChannel { return c }
        return shelf.items.first { !Names.isHeading($0.name) } ?? shelf.items.first
    }

    @ViewBuilder private func content(beside: Bool, dots: Bool) -> some View {
        let items = shelf.items
        if shelf.key.isEmpty {
            LoadingView(text: "Loading channels…")
        } else if items.isEmpty {
            if group == AppModel.favouritesGroup {
                MessageView(icon: "heart", title: "No favourite channels yet", text: "Hold a channel to add it.", art: "heart")
            } else {
                MessageView(icon: "tv", title: "No channels here")
            }
        } else {
            BigList(count: items.count, stamp: shelf.key, pulse: model.rowPulse(minute.now), height: 64,
                    tall: { Names.isHeading(items[$0].name) ? 44 : nil },
                    go: { model.placeOfPlaying(items) }, goKey: "\(shelf.key)|\(model.player == nil ? "" : model.nowPlayingKey)",
                    insets: UIEdgeInsets(top: 4 + SoftEdge.height, left: 0, bottom: 30, right: 0), clear: model.player != nil && !beside) { i in
                if i < items.count {
                    ChannelLine(model: model, channel: items[i], context: items, beside: beside, dots: dots, pulse: model.rowPulse(minute.now))
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .softTop()
        }
    }
}

extension AppModel {
    /// Changes when a list of channels has to be found again.
    func channelListKey(_ lib: LiveLibrary, _ g: String) -> String {
        let base = "\(g)|\(lib.channels.count)|\(lib.channels.first?.ref.id ?? "")|\(lib.channels.last?.ref.id ?? "")"
        return g == Self.favouritesGroup ? base + "|\(favourites.map(\.ref.key).hashValue)" : base
    }

    /// Puts the channels of a category on the shelf, in the provider's order or from A to Z (without the titles that stand between them).
    func fill(_ shelf: Shelf<Channel>, _ lib: LiveLibrary, _ g: String, _ key: String, byName: Bool = false) {
        if g == Self.favouritesGroup { shelf.want(key, quick: favouriteChannels) { [] }; return }
        if g == Self.recent { shelf.want(key, quick: recentChannels) { [] }; return }
        let all = lib.channels
        if byName {
            shelf.want(key) {
                all.compactMap { c in (g == AppModel.all || c.isIn(g)) && !Names.isHeading(c.name) ? (Names.inLine(Names.channel(c.name).title), c) : nil }
                    .enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
            }
            return
        }
        if g == Self.all { shelf.want(key, quick: all) { [] }; return }
        shelf.want(key) { all.filter { $0.isIn(g) } }
    }

    /// Changes when something in the rows on the screen may look different.
    func rowPulse(_ now: Int) -> String { "\(player == nil ? "" : nowPlayingKey)|\(favouriteKeys.count)|\(epgStamp)|\(now / 30_000)|\(settings.tidyNames)" }

    var nowPlayingChannel: Channel? {
        let p = nowPlayingKey.components(separatedBy: "|")
        guard p.count >= 3, let k = ContentKind(rawValue: p[1]), k == .live else { return nil }
        return channel(for: MediaRef(playlistId: p[0], kind: .live, id: p.dropFirst(2).joined(separator: "|")))
    }

    func placeOfPlaying(_ list: [Channel]) -> Int? {
        guard player != nil, let c = nowPlayingChannel else { return nil }
        return list.firstIndex { $0.ref.id == c.ref.id }
    }

    /// A tap on a channel: the first plays it (in the picture beside the list, if there is one), the next fills the screen.
    func tapChannel(_ c: Channel, context: [Channel], beside: Bool) {
        if player != nil && nowPlayingKey == c.ref.key {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { playerMini = false }
            return
        }
        Knock.light()
        playChannel(c, context: context)
        // (The simple list has the picture on top of every page.)
        if beside || settings.layout == .list { playerMini = player != nil }
    }
}

/// One channel: its logo, what's on and how far along that is. Everything else is behind a long press.
struct ChannelLine: View {
    /// How high such a line is in a box of its own, with the room between two of them.
    static let boxHeight: CGFloat = 68
    let model: AppModel
    let channel: Channel
    let context: [Channel]
    var beside = false
    var dots = true
    /// Each line has a box, across the whole page (see ListScreens).
    var boxed = false
    /// Changes when the row has to be drawn again: it reads the model without watching it.
    var pulse = ""

    var body: some View {
        if Names.isHeading(channel.name) { heading } else { line }
    }

    /// Playlists put titles between channels; they look like titles here.
    private var heading: some View {
        HStack(spacing: 10) {
            Text(Tidy.channel(channel.name).title).font(.wide(12.5, .semibold)).foregroundStyle(Theme.metalText).lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
            LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing).frame(minWidth: 10).frame(height: 0.8)
        }
        .padding(.leading, boxed ? 18 : 12).padding(.trailing, boxed ? 12 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.bottom, 9)
        .accessibilityAddTraits(.isHeader)
    }

    private var line: some View {
        let playing = model.player != nil && model.nowPlayingKey == channel.ref.key
        let now = model.nowNext(channel).0
        let saved = model.isFavourite(channel.ref)
        return HStack(spacing: 0) {
            Button { model.tapChannel(channel, context: context, beside: beside) } label: {
                HStack(spacing: 11) {
                    LogoPlate(url: channel.logo, name: channel.name, size: 44)
                        .overlay(alignment: .bottomTrailing) { if saved && !dots { HeartMark() } }
                    VStack(alignment: .leading, spacing: 4) {
                        let under = now?.title ?? Tidy.channel(channel.name).note.ifBlank(Tidy.group(channel.group).title), shade = playing && now != nil ? Theme.muted : Theme.dim
                        if dots {
                            HStack(spacing: 6) {
                                ChannelName(name: channel.name, size: 15.5)
                                if saved { Image(systemName: "heart.fill").font(.system(size: 9)).foregroundColor(Theme.accentBright) }
                            }
                            Text(under).font(.system(size: 12.5)).foregroundColor(shade).lineLimit(1)
                        } else {
                            ChannelName(name: channel.name, size: 15.5, tags: 0, lines: 2, taken: (boxed ? 97 : 83) + (playing ? 26 : 0))
                            UnderName(name: channel.name, text: under, color: shade)
                        }
                        if let now { Meter(value: now.progress(at: nowMs()), lit: playing, height: 2.5) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if playing { PlayingBars().frame(width: 15, height: 14).accessibilityLabel("Playing") }
                }
                .padding(.leading, 9).padding(.trailing, dots ? 2 : 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            if dots {
                Menu { ChannelActions(model: model, channel: channel, context: context) } label: {
                    Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundColor(Theme.dim)
                        .frame(width: 38, height: 52).contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(channel.name)")
            }
        }
        .background { if boxed { ListBox(on: playing) } else if playing { Chosen(radius: 14) } }
        .padding(.horizontal, boxed ? 12 : 5).padding(.vertical, boxed ? 3.5 : 1)
        .contextMenu { ChannelActions(model: model, channel: channel, context: context) }
    }
}

/// Rows give a little when they're pressed.
struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(configuration.isPressed ? 0.07 : 0)))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// Live TV held sideways: the chosen channel plays here, with what's on. Tap the picture for full screen.
struct LivePane: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let channel: Channel?
    let context: [Channel]
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LiveWindow(channel: channel, context: context, width: width, radius: 18)
            if let channel { ScrollView(showsIndicators: false) { ChannelFacts(channel: channel, later: 6).padding(.bottom, 20) } }
        }
        .padding(.top, 8)
    }
}

/// The place of the picture: a way to start watching, until the player itself stands there.
struct LiveWindow: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel?
    let context: [Channel]
    let width: CGFloat
    /// 0 for a picture from edge to edge.
    var radius: CGFloat = 18
    private var reach: CGFloat { min(170, max(96, width * 0.36)) }

    var body: some View {
        let playing = channel != nil && model.player != nil && model.nowPlayingKey == channel!.ref.key
        Button { if let channel { model.tapChannel(channel, context: context, beside: true) } } label: {
            ZStack {
                Color.black
                if !playing {
                    LivingPicture(name: "lens").opacity(0.5)
                    if channel != nil {
                        Image(systemName: "play.fill").font(.system(size: 23, weight: .bold)).foregroundColor(.white).offset(x: 2)
                            .frame(width: 62, height: 62).glass(Circle())
                    }
                }
            }
            .frame(width: width, height: width * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay { if radius > 0 { MetalEdge(radius: radius) } }
        }
        .buttonStyle(.plain)
        .disabled(playing || channel == nil)
        .accessibilityLabel("Watch \(channel?.name ?? "")")
        .background { RoomLight(reach: reach).padding(-reach).accessibilityHidden(true) }
        .background(PlayersPlace())
    }
}

/// Tells the player where it may stand while it's small.
struct PlayersPlace: View {
    @EnvironmentObject var model: AppModel
    /// Goes there when the place moves, instead of being there at once.
    var glides = false
    @State private var me = UUID()
    var body: some View {
        GeometryReader { g in
            let here = g.frame(in: .global)
            Color.clear
                .onAppear { model.dockKeeper = me; model.liveDock = here }
                .onChange(of: here) { now in
                    guard model.dockKeeper == me else { return }
                    if glides { withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) { model.liveDock = now } } else { model.liveDock = now }
                }
                // Another one may have taken over by then.
                .onDisappear { if model.dockKeeper == me { model.dockKeeper = nil; model.liveDock = nil } }
        }
    }
}

/// What's on a channel now, what you can do with it, and what's next.
struct ChannelFacts: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let channel: Channel
    var later = 5
    var low = false

    var body: some View {
        let t = minute.now
        let on = model.nowNext(channel, now: t).0
        let next = Array(model.programmes(for: channel).lazy.filter { $0.start > t }.prefix(later))
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 12) {
                if !low { LogoPlate(url: channel.logo, name: channel.name, size: 46) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(on?.title ?? Tidy.channel(channel.name).title).font(.wide(16.5, .bold)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.85)
                    if on != nil { ChannelName(name: channel.name, size: 13.5, weight: .medium, place: true, tags: 2, lines: 2) }
                    else { Text(Tidy.group(channel.group).title).font(.system(size: 13.5)).foregroundColor(Theme.dim).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if low { heart }
            }
            if let on { ProgrammeMeter(programme: on, now: t) }
            if !low {
                HStack(spacing: 10) {
                    heart
                    if channel.hasCatchup { RoundGlass(icon: "clock.arrow.circlepath", label: "Catch-up", size: 42) { model.channelPage = .init(channel: channel, catchup: true) } }
                    if model.epgMatch[channel.id] != nil { RoundGlass(icon: "calendar", label: "Whole guide", size: 42) { model.channelPage = .init(channel: channel, catchup: false) } }
                }
            }
            if !next.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(next) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(Fmt.clock(p.start, use24h: model.settings.use24h)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundColor(Theme.dim)
                                .frame(width: model.settings.use24h ? 40 : 62, alignment: .leading)
                            Text(p.title).font(.system(size: 14.5)).foregroundColor(Theme.muted).lineLimit(1)
                        }
                    }
                }
                .padding(.top, low ? 0 : 4)
            }
        }
    }

    private var heart: some View {
        let on = model.isFavourite(channel.ref)
        return RoundGlass(icon: on ? "heart.fill" : "heart", label: on ? "Remove from favourites" : "Add to favourites", size: 42, on: on) { model.toggleFavourite(channel) }
    }
}

/// Start time, how far through, end time.
struct ProgrammeMeter: View {
    @EnvironmentObject var model: AppModel
    let programme: Programme
    var now = nowMs()
    /// Over a picture the times need to be lighter.
    var bright = false
    var body: some View {
        HStack(spacing: 10) {
            Text(Fmt.clock(programme.start, use24h: model.settings.use24h)).fixedSize()
            Meter(value: programme.progress(at: now), lit: true, height: 3.5)
            Text(Fmt.clock(programme.stop, use24h: model.settings.use24h)).fixedSize()
        }
        .font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundColor(bright ? Theme.ivory : Theme.dim)
    }
}

/// What you can do with a channel, for its menu.
struct ChannelActions: View {
    @ObservedObject var model: AppModel
    let channel: Channel
    let context: [Channel]
    var body: some View {
        Button { model.playChannel(channel, context: context) } label: { Label("Watch", systemImage: "play.fill") }
        if channel.hasCatchup { Button { model.channelPage = .init(channel: channel, catchup: true) } label: { Label("Catch-up", systemImage: "clock.arrow.circlepath") } }
        Button { model.channelPage = .init(channel: channel, catchup: false) } label: { Label("What's on", systemImage: "calendar") }
        Button { model.toggleFavourite(channel) } label: {
            Label(model.isFavourite(channel.ref) ? "Remove from favourites" : "Add to favourites", systemImage: model.isFavourite(channel.ref) ? "heart.slash" : "heart")
        }
        if model.isFavourite(channel.ref), model.favouriteChannels.count > 1 { Button { model.sorting = true } label: { Label("Change the order", systemImage: "arrow.up.arrow.down") } }
    }
}
