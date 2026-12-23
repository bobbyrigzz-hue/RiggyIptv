import SwiftUI

/// Categories beside their contents.
struct GroupedLayout<Content: View>: View {
    let groups: [String]
    @Binding var selected: String
    var extra: [String] = []
    @ViewBuilder let content: Content

    var body: some View {
        #if os(tvOS)
        HStack(alignment: .top, spacing: Theme.gap) {
            GroupList(groups: groups, selected: $selected, extra: extra).frame(width: 360)
            content.frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Theme.pad)
        #else
        HStack(spacing: 0) {
            CategoryColumn(groups: extra + [AppModel.all] + groups, selected: $selected)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        #endif
    }
}

#if os(iOS)
/// The categories, between the menu and the list.
struct CategoryColumn: View {
    @Environment(\.horizontalSizeClass) private var size
    let groups: [String]
    @Binding var selected: String

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groups, id: \.self) { g in
                        let on = g == selected
                        Button { selected = g } label: {
                            Text(g).font(.system(size: size == .regular ? 16 : 13, weight: on ? .bold : .medium))
                                .foregroundColor(on ? .white : Theme.dim)
                                .lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.leading, 12).padding(.trailing, 4)
                                .background(alignment: .leading) {
                                    if on {
                                        ZStack(alignment: .leading) {
                                            LinearGradient(colors: [Theme.accent.opacity(0.38), Theme.accent.opacity(0.04)], startPoint: .leading, endPoint: .trailing)
                                            Capsule().fill(Theme.accentBright).frame(width: 3, height: 24)
                                        }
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
        .frame(width: size == .regular ? 190 : 98)
        .background(Color.white.opacity(0.025).ignoresSafeArea())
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
                        ScrollView {
                            LazyVStack(spacing: Theme.tv ? 8 : 4) {
                                ForEach(channels) { c in ChannelRow(channel: c, context: channels) }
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

    private func filtered(_ lib: LiveLibrary) -> [Channel] {
        if group == AppModel.all { return lib.channels }
        if group == favouritesGroup { return lib.channels.filter { model.isFavourite($0.ref) } }
        return lib.channels.filter { $0.group == group }
    }
}

struct ChannelRow: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    let context: [Channel]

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
            Button { model.playChannel(channel, context: context) } label: {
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
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(playing ? Theme.accent.opacity(0.28) : .clear))
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        Button { model.playChannel(channel, context: context) } label: { Label("Watch", systemImage: "play.fill") }
        if channel.hasCatchup { Button { model.channelPage = .init(channel: channel, catchup: true) } label: { Label("Catch-up", systemImage: "clock.arrow.circlepath") } }
        Button { model.channelPage = .init(channel: channel, catchup: false) } label: { Label("What's on", systemImage: "calendar") }
        Button { model.toggleFavourite(channel) } label: {
            Label(model.isFavourite(channel.ref) ? "Remove from favourites" : "Add to favourites", systemImage: model.isFavourite(channel.ref) ? "heart.slash" : "heart")
        }
    }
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
                GroupedLayout(groups: lib.groups, selected: model.groupBinding(.guide)) {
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
                    GroupedLayout(groups: groups, selected: model.groupBinding(.catchup)) {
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
