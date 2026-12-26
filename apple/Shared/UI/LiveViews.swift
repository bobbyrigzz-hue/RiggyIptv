import SwiftUI

/// Categories beside their contents.
struct GroupedLayout<Content: View>: View {
    let groups: [String]
    @Binding var selected: String
    var extra: [String] = []
    /// Whose item counts to show beside the names when there's room.
    var section: AppSection = .live
    @ViewBuilder let content: Content

    var body: some View {
        #if os(tvOS)
        HStack(alignment: .top, spacing: Theme.gap) {
            GroupList(groups: groups, selected: $selected, extra: extra).frame(width: 360)
            content.frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Theme.pad)
        #else
        GeometryReader { g in
            HStack(spacing: 0) {
                CategoryColumn(groups: extra + [AppModel.all] + groups, selected: $selected, section: section,
                               width: g.size.width > 900 ? 216 : g.size.width > 560 ? 168 : 98)
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        #endif
    }
}

#if os(iOS)
/// The categories, between the menu and the list.
struct CategoryColumn: View {
    @EnvironmentObject var model: AppModel
    let groups: [String]
    @Binding var selected: String
    let section: AppSection
    let width: CGFloat

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groups, id: \.self) { g in
                        let on = g == selected
                        Button { selected = g } label: {
                            HStack(spacing: 6) {
                                Text(g).font(.system(size: width > 100 ? 15 : 13, weight: on ? .bold : .medium))
                                    .foregroundColor(on ? .white : Theme.dim)
                                    .lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                if width > 100, let n = model.groupCounts[section]?[g] {
                                    Text(n.formatted()).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundColor(on ? .white : Theme.dim)
                                }
                            }
                                .padding(.leading, 12).padding(.trailing, width > 100 ? 12 : 4)
                                .background(alignment: .leading) {
                                    if on {
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .fill(LinearGradient(colors: [Theme.accent.opacity(0.52), Theme.accent.opacity(0.12)], startPoint: .leading, endPoint: .trailing))
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(g)
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    }
                    ParentalChip().padding(6)
                }
                .padding(.bottom, 20)
            }
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
        .frame(width: width)
    }
}
#endif

struct LiveView: View {
    @EnvironmentObject var model: AppModel
    private var group: String { model.lastGroup[.live] ?? AppModel.all }
    private let favouritesGroup = "★ Favourites"

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                let channels = filtered(lib)
                GroupedLayout(groups: lib.groups, selected: model.groupBinding(.live), extra: [favouritesGroup]) {
                    if channels.isEmpty {
                        MessageView(icon: "tv", title: group == favouritesGroup ? "No favourite channels yet" : "No channels here")
                    } else {
                        #if os(iOS)
                        // Held sideways there's room for the picture beside the list.
                        GeometryReader { g in
                            let pane = min(380, g.size.width * 0.47)
                            let wide = g.size.width > 430
                            HStack(alignment: .top, spacing: 14) {
                                list(channels, beside: wide)
                                if wide { LivePane(first: channels[0], context: channels, width: pane).frame(width: pane, alignment: .leading) }
                            }
                            .padding(.trailing, wide ? 8 : 0)
                        }
                        #else
                        list(channels, beside: false)
                        #endif
                    }
                }
            }
        }
    }

    private func list(_ channels: [Channel], beside: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: Theme.tv ? 8 : 4) {
                ForEach(channels) { c in ChannelRow(channel: c, context: channels, beside: beside) }
            }
            .padding(.vertical, 8)
            #if os(iOS)
            .padding(.horizontal, 4)
            #endif
        }
    }

    private func filtered(_ lib: LiveLibrary) -> [Channel] {
        if group == AppModel.all { return lib.channels }
        if group == favouritesGroup { return lib.channels.filter { model.isFavourite($0.ref) } }
        return lib.channels.filter { $0.group == group }
    }
}

#if os(iOS)
/// Live TV held sideways: the chosen channel plays here, with what's on. Tap the picture for full screen.
struct LivePane: View {
    @EnvironmentObject var model: AppModel
    let first: Channel
    let context: [Channel]
    let width: CGFloat

    private var channel: Channel {
        guard model.player != nil, let c = model.liveShown.value?.channels.first(where: { $0.ref.key == model.nowPlayingKey }) else { return first }
        return c
    }

    var body: some View {
        let ch = channel
        let playing = model.player != nil && model.nowPlayingKey == ch.ref.key
        let now = nowMs()
        let on = model.nowNext(ch, now: now).0
        let later = model.programmes(for: ch).filter { $0.start > now }.prefix(4)
        VStack(alignment: .leading, spacing: 9) {
            Button { model.playChannel(ch, context: context); model.playerMini = true } label: {
                ZStack {
                    Theme.panel
                    if !playing {
                        VStack(spacing: 8) {
                            ChannelLogo(url: ch.logo)
                            Label("Watch", systemImage: "play.fill").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        }
                    }
                }
                .frame(width: width, height: width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(playing)
            .accessibilityLabel("Watch \(ch.name)")
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { model.liveDock = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { model.liveDock = $0 }
                    .onDisappear { model.liveDock = nil }
            })
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(on?.title ?? ch.name).font(.system(size: 18, weight: .bold)).foregroundColor(.white).lineLimit(2)
                    if let on {
                        Text(ch.name).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.muted).lineLimit(1)
                        Text("\(Fmt.clock(on.start, use24h: model.settings.use24h)) to \(Fmt.clock(on.stop, use24h: model.settings.use24h))")
                            .font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if ch.hasCatchup {
                    round("clock.arrow.circlepath", "Catch-up") { model.channelPage = .init(channel: ch, catchup: true) }
                }
                round(model.isFavourite(ch.ref) ? "heart.fill" : "heart", "Favourite") { model.toggleFavourite(ch) }
            }
            if let on { ProgressView(value: on.progress(at: now)).tint(Theme.accentBright) }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(later)) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(Fmt.clock(p.start, use24h: model.settings.use24h)).monospacedDigit().foregroundColor(Theme.dim).frame(width: model.settings.use24h ? 42 : 64, alignment: .leading)
                            Text(p.title).foregroundColor(Theme.muted).lineLimit(1)
                        }
                        .font(.system(size: 14))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.top, 8)
    }

    private func round(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                .frame(width: 38, height: 38).background(Circle().fill(Theme.panel)).overlay(Circle().strokeBorder(Theme.metal, lineWidth: 1))
                .frame(width: 42, height: 42).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
#endif

#if os(iOS)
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
    }
}
#endif

struct ChannelRow: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    let context: [Channel]
    /// The picture is shown beside the list: the first tap plays there, the second opens it full screen.
    var beside = false

    var body: some View {
        #if os(iOS)
        phone
        #else
        HStack(spacing: Theme.tv ? 14 : 8) {
            Button { model.playChannel(channel, context: context) } label: {
                HStack(spacing: Theme.tv ? 18 : 10) {
                    if channel.number > 0 {
                        Text("\(channel.number)").font(Theme.small).foregroundColor(Theme.dim).frame(width: Theme.tv ? 70 : 34, alignment: .trailing)
                    }
                    ChannelLogo(url: channel.logo)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(channel.name).font(Theme.bodyBold).lineLimit(1)
                        nowLine
                    }
                    Spacer(minLength: 0)
                    #if os(tvOS)
                    if channel.hasCatchup { Badge(text: "CATCH-UP", color: Theme.ember) }
                    #endif
                }
            }
            .buttonStyle(RowButtonStyle())

            if channel.hasCatchup {
                NavigationLink { CatchupView(channel: channel) } label: {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: Theme.tv ? 30 : 18))
                        .frame(width: Theme.tv ? 80 : 40, height: Theme.tv ? 80 : 40)
                }
                .buttonStyle(RoundIconButtonStyle())
                .accessibilityLabel("Catch up")
            }
            Button { model.toggleFavourite(channel) } label: {
                Image(systemName: model.isFavourite(channel.ref) ? "heart.fill" : "heart")
                    .font(.system(size: Theme.tv ? 30 : 18))
                    .foregroundColor(model.isFavourite(channel.ref) ? Theme.pink : .white)
                    .frame(width: Theme.tv ? 80 : 40, height: Theme.tv ? 80 : 40)
            }
            .buttonStyle(RoundIconButtonStyle())
            .accessibilityLabel("Favourite")
        }
        #endif
    }

    #if os(iOS)
    /// Tap to watch. Everything else about the channel is behind the dots (or a long press).
    private var phone: some View {
        let playing = model.player != nil && model.nowPlayingKey == channel.ref.key
        return HStack(spacing: 0) {
            Button {
                if playing { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { model.playerMini = false }; return }
                model.playChannel(channel, context: context)
                if beside { model.playerMini = true }
            } label: {
                HStack(spacing: 10) {
                    ChannelLogo(url: channel.logo)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(channel.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                            if model.isFavourite(channel.ref) { Image(systemName: "heart.fill").font(.system(size: 10)).foregroundColor(Theme.accentBright) }
                        }
                        let now = model.nowNext(channel).0
                        Text(now?.title ?? channel.group).font(.system(size: 12.5)).foregroundColor(Theme.dim).lineLimit(1)
                        if let now {
                            GeometryReader { g in
                                Capsule().fill(Color.white.opacity(0.12))
                                    .overlay(alignment: .leading) { Capsule().fill(Theme.accentBright).frame(width: g.size.width * now.progress(at: nowMs())) }
                            }
                            .frame(height: 2.5)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8).padding(.leading, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { actions } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundColor(Theme.dim)
                    .frame(width: 34, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(channel.name)")
        }
        .background {
            if playing {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.hex(0x1B1214))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
            }
        }
        .contextMenu { actions }
    }

    private var actions: some View { ChannelActions(model: model, channel: channel, context: context) }
    #endif

    @ViewBuilder private var nowLine: some View {
        let (now, _) = model.nowNext(channel)
        if let now {
            let span = max(1, now.stop - now.start)
            let p = Double(nowMs() - now.start) / Double(span)
            HStack(spacing: 8) {
                Text(now.title).font(Theme.small).foregroundColor(Theme.muted).lineLimit(1)
                ProgressView(value: min(1, max(0, p))).tint(Theme.accentBright).frame(width: Theme.tv ? 120 : 50)
            }
        } else {
            Text(channel.group).font(Theme.small).foregroundColor(Theme.dim).lineLimit(1)
        }
    }
}

// MARK: TV guide

struct GuideView: View {
    @EnvironmentObject var model: AppModel
    private var group: String { model.lastGroup[.guide] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                let channels = group == AppModel.all ? lib.channels : lib.channels.filter { $0.group == group }
                GroupedLayout(groups: lib.groups, selected: model.groupBinding(.guide), section: .guide) {
                    VStack(alignment: .leading, spacing: 8) {
                        guideStatus
                        ScrollView {
                            LazyVStack(spacing: Theme.tv ? 8 : 4) {
                                ForEach(channels) { c in
                                    NavigationLink { ScheduleView(channel: c) } label: { GuideRow(channel: c) }
                                        .buttonStyle(RowButtonStyle())
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    #if os(iOS)
                    .padding(.horizontal, 4)
                    #endif
                }
            }
            .onAppear { model.ensureEpg() }
        }
    }

    @ViewBuilder private var guideStatus: some View {
        switch model.epg {
        case .loading: Label("Loading the TV guide…", systemImage: "hourglass").font(Theme.small).foregroundColor(Theme.muted)
        case .failed(let m):
            HStack {
                Text("TV guide unavailable: \(m)").font(Theme.small).foregroundColor(Theme.amber).lineLimit(2)
                Button("Retry") { model.ensureEpg(force: true) }.buttonStyle(PillButtonStyle())
            }
        case .ready(let d) where !d.warning.isEmpty: Text(d.warning).font(Theme.small).foregroundColor(Theme.amber)
        default: EmptyView()
        }
    }
}

struct GuideRow: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    var body: some View {
        let (now, next) = model.nowNext(channel)
        HStack(spacing: Theme.tv ? 18 : 10) {
            ChannelLogo(url: channel.logo)
            VStack(alignment: .leading, spacing: 3) {
                Text(channel.name).font(Theme.bodyBold).lineLimit(1)
                if let now {
                    Text("\(Fmt.clock(now.start, use24h: model.settings.use24h))  \(now.title)").font(Theme.small).foregroundColor(Theme.muted).lineLimit(1)
                } else {
                    Text("No guide information").font(Theme.small).foregroundColor(Theme.dim)
                }
                if let next {
                    Text("Next \(Fmt.clock(next.start, use24h: model.settings.use24h))  \(next.title)").font(Theme.tiny).foregroundColor(Theme.dim).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            #if os(tvOS)
            if channel.hasCatchup { Badge(text: "CATCH-UP", color: Theme.ember) }
            Image(systemName: "chevron.right").foregroundColor(Theme.dim)
            #endif
        }
    }
}

/// One channel's guide: past programmes (playable with catch-up), what's on now, and what's next.
struct ScheduleView: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel

    var body: some View {
        let now = nowMs()
        let list = model.programmes(for: channel).filter { $0.stop > now - max(1, channel.catchupDays) * Catchup.dayMs && $0.start < now + 36 * 3_600_000 }
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.tv ? 8 : 4) {
                    HStack(spacing: Theme.gap) {
                        ChannelLogo(url: channel.logo)
                        ScreenTitle(title: channel.name, subtitle: channel.group)
                    }
                    HStack(spacing: 10) {
                        Button("Watch live") { model.playChannel(channel, context: [channel]) }.buttonStyle(PillButtonStyle(primary: true))
                        if channel.hasCatchup {
                            NavigationLink("Catch-up") { CatchupView(channel: channel).screenBackground() }.buttonStyle(PillButtonStyle())
                        }
                    }
                    .padding(.bottom, 12)
                    if list.isEmpty {
                        Text(model.epg.isLoading ? "Loading the TV guide…" : "No guide information for this channel.")
                            .font(Theme.body).foregroundColor(Theme.muted)
                    }
                    ForEach(list) { p in
                        programmeRow(p, now: now).id(p.id)
                    }
                }
                .padding(Theme.pad)
            }
            .onAppear {
                if let cur = list.first(where: { $0.isOn(at: now) }) { proxy.scrollTo(cur.id, anchor: .center) }
                model.refreshReminders()
            }
        }
    }

    @ViewBuilder private func programmeRow(_ p: Programme, now: Int) -> some View {
        let isNow = p.isOn(at: now)
        let past = p.stop <= now
        let canCatchup = channel.hasCatchup && Catchup.isWatchable(p, days: channel.catchupDays, now: now, trustArchiveFlag: false)
        let future = p.start > now
        HStack(spacing: 8) {
        Button {
            if isNow { model.playChannel(channel, context: [channel]) }
            else if canCatchup { model.playCatchup(channel, p) }
        } label: {
            HStack(alignment: .top, spacing: Theme.gap) {
                Text(Fmt.clock(p.start, use24h: model.settings.use24h)).font(Theme.bodyBold).foregroundColor(isNow ? Theme.accentBright : Theme.muted)
                    .frame(width: Theme.tv ? 120 : 60, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(p.title).font(Theme.bodyBold).lineLimit(1)
                        if isNow { Badge(text: "NOW", color: Theme.accent) }
                        if past && canCatchup { Badge(text: "CATCH-UP", color: Theme.ember) }
                    }
                    if !p.description.isEmpty {
                        Text(p.description).font(Theme.small).foregroundColor(Theme.dim).lineLimit(2)
                    }
                }
            }
            .opacity(past && !canCatchup ? 0.55 : 1)
        }
        .buttonStyle(RowButtonStyle(selected: isNow))
        .disabled(!(isNow || canCatchup))
        #if os(iOS)
        if future {
            let on = model.hasReminder(channel, p)
            Button { model.toggleReminder(channel, p) } label: {
                Image(systemName: on ? "bell.fill" : "bell")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(on ? Theme.amber : .white)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(RoundIconButtonStyle())
            .accessibilityLabel(on ? "Remove reminder" : "Remind me")
        }
        #endif
        }
    }
}

// MARK: catch-up

/// Every channel that keeps recordings: pick a channel, then a day, then a programme.
struct CatchupChannelsView: View {
    @EnvironmentObject var model: AppModel
    private var group: String { model.lastGroup[.catchup] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                let all = lib.channels.filter(\.hasCatchup)
                let groups = lib.groups.filter { g in all.contains { $0.group == g } }
                let channels = group == AppModel.all ? all : all.filter { $0.group == group }
                if all.isEmpty {
                    MessageView(icon: "clock.arrow.circlepath", title: "No catch-up in this playlist",
                                text: "Your provider doesn't keep recordings for these channels.")
                } else {
                    GroupedLayout(groups: groups, selected: model.groupBinding(.catchup), section: .catchup) {
                        ScrollView {
                            LazyVStack(spacing: Theme.tv ? 8 : 4) {
                                ForEach(channels) { c in
                                    NavigationLink { CatchupView(channel: c).screenBackground() } label: {
                                        HStack(spacing: 12) {
                                            ChannelLogo(url: c.logo)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(c.name).font(Theme.bodyBold).lineLimit(1)
                                                Text("Last \(c.catchupDays) day\(c.catchupDays == 1 ? "" : "s")").font(Theme.small).foregroundColor(Theme.dim)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                    }
                                    .buttonStyle(RowButtonStyle())
                                }
                            }
                            .padding(.vertical, 8)
                            #if os(iOS)
                            .padding(.horizontal, 4)
                            #endif
                        }
                    }
                }
            }
        }
    }
}


struct CatchupView: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    @State private var day = 0
    init(channel: Channel) { self.channel = channel }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            HStack(spacing: Theme.gap) {
                ChannelLogo(url: channel.logo)
                ScreenTitle(title: channel.name, subtitle: "Recordings kept for \(channel.catchupDays) day\(channel.catchupDays == 1 ? "" : "s")")
            }
            LoadSwitch(load: model.catchup(for: channel), loadingText: "Loading recordings…", retry: { model.ensureCatchup(channel, force: true) }) { all in
                let now = nowMs()
                let trust = all.contains { $0.hasArchive }
                let watchable = all.filter { Catchup.isWatchable($0, days: channel.catchupDays, now: now, trustArchiveFlag: trust) }.sorted { $0.start > $1.start }
                let days = orderedGroups(watchable.map { Fmt.day($0.start) })
                if watchable.isEmpty {
                    MessageView(icon: "clock.arrow.circlepath", title: "No recordings available",
                                text: "Your provider didn't list any past programmes for this channel yet.")
                } else {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                                    Button(i == 0 && d == Fmt.day(now) ? "Today" : d) { day = i }
                                        .buttonStyle(PillButtonStyle(primary: i == day))
                                }
                            }
                            .padding(.vertical, Theme.tv ? 16 : 4)
                            .padding(.horizontal, 4)
                        }
                        let chosen = days.indices.contains(day) ? days[day] : (days.first ?? "")
                        ScrollView {
                            LazyVStack(spacing: Theme.tv ? 8 : 4) {
                                ForEach(watchable.filter { Fmt.day($0.start) == chosen }) { p in
                                    Button { model.playCatchup(channel, p) } label: {
                                        HStack(alignment: .top, spacing: Theme.gap) {
                                            Text(Fmt.clock(p.start, use24h: model.settings.use24h)).font(Theme.bodyBold).foregroundColor(Theme.muted)
                                                .frame(width: Theme.tv ? 120 : 60, alignment: .leading)
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack {
                                                    Text(p.title).font(Theme.bodyBold).lineLimit(1)
                                                    if p.isOn(at: now) { Badge(text: "ON NOW", color: Theme.accent) }
                                                }
                                                if !p.description.isEmpty {
                                                    Text(p.description).font(Theme.small).foregroundColor(Theme.dim).lineLimit(2)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                            Text("\(Catchup.durationMinutes(p)) min").font(Theme.small).foregroundColor(Theme.dim)
                                        }
                                    }
                                    .buttonStyle(RowButtonStyle())
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(Theme.pad)
        .onAppear { model.ensureCatchup(channel) }
    }
}
