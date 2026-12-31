import SwiftUI

/// The top of a channel's own page: its logo, its name and a line about it.
struct ChannelHead: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    let detail: String
    var body: some View {
        let p = Tidy.channel(channel.name)
        HStack(spacing: 15) {
            LogoPlate(url: channel.logo, name: channel.name, size: 66)
            VStack(alignment: .leading, spacing: 5) {
                Text(p.title).font(.wide(21, .bold)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.75)
                HStack(spacing: 7) {
                    if !p.place.isEmpty { PlacePin(place: p.place, size: 17) }
                    ForEach(p.tags, id: \.self) { Tag(text: $0) }
                    Text(detail).font(.system(size: 13.5)).foregroundColor(Theme.dim).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Days to choose from, like pages of a desk calendar.
struct DayStrip: View {
    struct Day: Identifiable, Equatable { let id: String; let date: Date; let count: Int }
    let days: [Day]
    @Binding var chosen: String
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(days) { d in
                        let on = d.id == chosen
                        Button { Knock.chosen(); chosen = d.id } label: {
                            VStack(spacing: 2) {
                                Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                                    .font(.system(size: 11.5, weight: .medium)).foregroundColor(on ? .white : Theme.dim)
                                Text(d.date.formatted(.dateTime.day())).font(.wide(19, .bold)).foregroundStyle(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.metalText))
                            }
                            .frame(width: 58, height: 58)
                            .background {
                                if on { Chosen(radius: 15, light: false) }
                                else { RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.lacquer).overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.8)) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CardButtonStyle())
                        .id(d.id)
                        .accessibilityLabel(d.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Theme.pad)
            }
            .onAppear { proxy.scrollTo(chosen, anchor: .center) }
        }
    }
}

/// One programme in a list by time.
private struct ProgrammeLine<Side: View>: View {
    @EnvironmentObject var model: AppModel
    let programme: Programme
    var airing = false
    var faint = false
    var seen = 0.0
    var length = ""
    let tap: (() -> Void)?
    @ViewBuilder var side: Side

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button { tap?() } label: {
                HStack(alignment: .top, spacing: 14) {
                    Text(Fmt.clock(programme.start, use24h: model.settings.use24h)).font(.wide(13.5, .semibold)).monospacedDigit()
                        .foregroundStyle(airing ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.dim)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: model.settings.use24h ? 54 : 74, alignment: .leading).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(programme.title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                        if airing { ProgrammeMeter(programme: programme) }
                        if !programme.description.isBlank { Text(programme.description).font(.system(size: 13.5)).foregroundColor(Theme.dim).lineSpacing(1.5).lineLimit(airing ? 4 : 2) }
                        if seen > 0.01 && seen < 0.97 { Meter(value: seen, height: 2.5).frame(maxWidth: 180) }
                        if !length.isEmpty { Text(length).font(.system(size: 12.5)).foregroundColor(Theme.dim) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 13).padding(.leading, 14).padding(.trailing, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            .disabled(tap == nil)
            side.padding(.top, 5).padding(.trailing, 5)
        }
        .opacity(faint ? 0.45 : 1)
        .background { if airing { Chosen(radius: 16) } }
        .overlay(alignment: .bottom) { if !airing { Rectangle().fill(.white.opacity(0.06)).frame(height: 0.6).padding(.leading, 14) } }
    }
}

/// Everything on one channel: what's been, what's on and what's coming.
struct ScheduleScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let channel: Channel

    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        let now = minute.now
        let list = model.programmes(for: channel).filter { $0.stop > now - max(1, channel.catchupDays) * Catchup.dayMs && $0.start < now + 7 * Catchup.dayMs }
        // The channel stays where it is; only its programmes move. Sideways it stands beside them.
        Group {
            if height == .compact {
                HStack(alignment: .top, spacing: 18) { top.frame(width: 290); programmes(list, now) }.padding(.leading, Theme.pad)
            } else {
                VStack(spacing: 6) { top.padding(.horizontal, Theme.pad); programmes(list, now) }
            }
        }
        .frame(maxWidth: 900).frame(maxWidth: .infinity)
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 15) {
            ChannelHead(channel: channel, detail: Tidy.group(channel.group).title)
            HStack(spacing: 10) {
                BigButton(icon: "play.fill", title: "Watch") { model.playChannel(channel, context: model.liveChannelsForPanel(channel.group)) }.frame(maxWidth: 300)
                if channel.hasCatchup {
                    NavigationLink { RecordingsScreen(channel: channel).screenBackground() } label: {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 19, weight: .semibold)).foregroundColor(.white).frame(width: 52, height: 52).glass(Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Catch-up")
                }
                RoundGlass(icon: model.isFavourite(channel.ref) ? "heart.fill" : "heart", label: "Favourite", size: 52, on: model.isFavourite(channel.ref)) { model.toggleFavourite(channel) }
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder private func programmes(_ list: [Programme], _ now: Int) -> some View {
        if list.isEmpty {
            EmptyScene(art: "guide", title: model.epg.isLoading ? "Loading the TV guide…" : "No guide for this channel")
        } else {
            ScrollViewReader { proxy in
                SoftScroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                            if i == 0 || !Calendar.current.isDate(date(list[i - 1].start), inSameDayAs: date(p.start)) { day(p.start) }
                            line(p, now).id(p.id)
                        }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 40)
                }
                .onAppear {
                    model.refreshReminders()
                    if let cur = list.first(where: { $0.isOn(at: now) }) { DispatchQueue.main.async { proxy.scrollTo(cur.id, anchor: UnitPoint(x: 0.5, y: 0.35)) } }
                }
            }
        }
    }

    private func date(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    private func day(_ ms: Int) -> some View {
        Text(Calendar.current.isDateInToday(date(ms)) ? "Today" : Calendar.current.isDateInTomorrow(date(ms)) ? "Tomorrow" : date(ms).formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .font(.wide(15, .bold)).foregroundStyle(Theme.metalText).padding(.top, 20).padding(.bottom, 8).padding(.leading, 14)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func line(_ p: Programme, _ now: Int) -> some View {
        let airing = p.isOn(at: now), future = p.start > now
        let again = !airing && !future && channel.hasCatchup && Catchup.isWatchable(p, days: channel.catchupDays, now: now, trustArchiveFlag: false)
        let act: (() -> Void)? = airing ? { model.playChannel(channel, context: model.liveChannelsForPanel(channel.group)) } : again ? { model.playCatchup(channel, p) } : nil
        ProgrammeLine(programme: p, airing: airing, faint: !airing && !future && !again, tap: act) {
            if future {
                let on = model.hasReminder(channel, p)
                Button { Knock.light(); model.toggleReminder(channel, p) } label: {
                    Image(systemName: on ? "bell.fill" : "bell").font(.system(size: 16, weight: .medium)).foregroundColor(on ? Theme.accentBright : Theme.dim).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(on ? "Remove reminder" : "Remind me")
            } else if again {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 15, weight: .medium)).foregroundColor(Theme.muted).frame(width: 44, height: 44).accessibilityLabel("Can be watched again")
            }
        }
    }
}

/// A channel's recordings: a day, then a programme.
struct RecordingsScreen: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    @State private var chosen = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ChannelHead(channel: channel, detail: "Kept for \(channel.catchupDays) day\(channel.catchupDays == 1 ? "" : "s")")
                RoundGlass(icon: "play.fill", label: "Watch live", size: 48) { model.playChannel(channel, context: model.liveChannelsForPanel(channel.group)) }
            }
            .padding(.horizontal, Theme.pad).padding(.top, 6)
            switch model.catchup(for: channel) {
            case .ready(let all): recordings(all)
            case .failed(let m): EmptyScene(art: "clock", title: "Couldn't load the recordings", text: m, actionTitle: "Try again") { model.ensureCatchup(channel, force: true) }
            default: LoadingView(text: "Loading recordings…")
            }
        }
        .frame(maxWidth: 820).frame(maxWidth: .infinity)
        .onAppear { model.ensureCatchup(channel) }
    }

    @ViewBuilder private func recordings(_ all: [Programme]) -> some View {
        let now = nowMs()
        let trust = all.contains { $0.hasArchive }
        let list = all.filter { Catchup.isWatchable($0, days: channel.catchupDays, now: now, trustArchiveFlag: trust) }.sorted { $0.start > $1.start }
        let byDay = Dictionary(grouping: list) { Fmt.format($0.start, "yyyy-MM-dd") }
        // The provider keeps a day even when it has no names for it: that one goes by the hour.
        let of = { (d: DayStrip.Day) -> [Programme] in
            byDay[d.id] ?? Catchup.hours(channelId: channel.epgId, from: Int(d.date.timeIntervalSince1970) * 1000, days: channel.catchupDays, now: now)
        }
        let days = lastDays(channel.catchupDays).filter { !of($0).isEmpty }.map { d in DayStrip.Day(id: d.id, date: d.date, count: of(d).count) }
        if days.isEmpty {
            EmptyScene(art: "clock", title: "No recordings yet", text: "Your provider hasn't listed any past programmes for this channel.")
        } else {
            let i = days.firstIndex { $0.id == chosen } ?? 0, day = days[i].id, here = of(days[i])
            DayStrip(days: days, chosen: Binding(get: { day }, set: { chosen = $0 }))
            SoftScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(here) { p in recording(p, now) }
                    // Just after midnight today has next to nothing yet, and what people missed was yesterday.
                    if here.count < 5, i + 1 < days.count {
                        Text(Calendar.current.isDateInYesterday(days[i + 1].date) ? "Yesterday" : days[i + 1].date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.wide(17, .bold)).foregroundStyle(Theme.metalText).padding(.horizontal, 12).padding(.top, 22).padding(.bottom, 8)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(of(days[i + 1])) { p in recording(p, now) }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 40)
            }
            .id(day)
        }
    }

    /// Today and the days before it that the provider keeps.
    private func lastDays(_ n: Int) -> [DayStrip.Day] {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        return (0...max(1, n)).compactMap { back in
            cal.date(byAdding: .day, value: -back, to: today).map { DayStrip.Day(id: Fmt.format(Int($0.timeIntervalSince1970) * 1000, "yyyy-MM-dd"), date: $0, count: 0) }
        }
    }

    private func recording(_ p: Programme, _ now: Int) -> some View {
        let item = model.catchupItem(channel, p)
        let seen = item.flatMap { i in model.history.first { $0.ref.key == i.ref.key }?.progress } ?? 0
        return ProgrammeLine(programme: p, airing: p.isOn(at: now), seen: seen, length: "\(Catchup.durationMinutes(p)) min", tap: { model.playCatchup(channel, p) }) {
            HStack(spacing: 0) {
                // To keep it, for when the provider has let go of it, or without internet. (Not before it's over.)
                if let item, p.stop < now, model.keepsTapes(channel) { EpisodeDownloadIcon(item: item, what: "recording") }
                Image(systemName: "play.fill").font(.system(size: 12, weight: .bold)).foregroundColor(.white).offset(x: 1)
                    .frame(width: 34, height: 34).background(Circle().fill(Theme.panel2)).overlay(Circle().strokeBorder(Theme.metal, lineWidth: 0.8)).padding(6).accessibilityHidden(true)
            }
        }
    }
}

/// Every channel that keeps recordings.
struct CatchupScreen: View {
    @EnvironmentObject var model: AppModel
    /// Only what's in the chosen category: the "Simple list" has the categories on a page of their own.
    var inside = false
    @StateObject private var shelf = Shelf<Channel>()
    @State private var groups: [String] = []
    private var group: String { model.lastGroup[.catchup] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.liveShown, loadingText: "Loading channels…", retry: model.retryLive) { lib in
                let key = model.channelListKey(lib, group)
                GeometryReader { g in
                    let rail: CGFloat = g.size.width > 900 ? 232 : g.size.width > 600 ? 178 : 104
                    HStack(spacing: 0) {
                        if !groups.isEmpty, !inside { CategoryRail(groups: groups, selected: model.groupBinding(.catchup), section: .catchup, width: rail) }
                        list.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .onAppear { fill(lib, key) }
                .onChange(of: key) { k in fill(lib, k) }
            }
        }
    }

    private func fill(_ lib: LiveLibrary, _ key: String) {
        let g = group, all = lib.channels
        shelf.want(key) { all.filter { $0.hasCatchup && (g == AppModel.all || $0.isIn(g)) && !Names.isHeading($0.name) } }
        let names = lib.groups
        Task {
            let have = await Task.detached(priority: .userInitiated) { let s = Set(all.lazy.filter(\.hasCatchup).flatMap(\.groups)); return names.filter(s.contains) }.value
            if have != groups { groups = have }
        }
    }

    @ViewBuilder private var list: some View {
        let items = shelf.items
        if shelf.key.isEmpty {
            LoadingView(text: "Loading channels…")
        } else if items.isEmpty {
            MessageView(icon: "clock.arrow.circlepath", title: group == AppModel.all ? "No catch-up in this playlist" : "Nothing here",
                        text: group == AppModel.all ? "Your provider doesn't keep recordings for these channels." : "No channel in this category keeps recordings.", art: "clock")
        } else {
            BigList(count: items.count, stamp: shelf.key, pulse: "\(model.settings.tidyNames)", height: inside ? ChannelLine.boxHeight : 62, insets: UIEdgeInsets(top: inside ? 1 : 4 + SoftEdge.height, left: 0, bottom: 30, right: 0), clear: model.player != nil && !inside) { i in
                if i < items.count { RecordingLine(model: model, channel: items[i], boxed: inside) }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .softTop()
        }
    }
}

/// A channel that keeps recordings, and for how long.
struct RecordingLine: View {
    let model: AppModel
    let channel: Channel
    var boxed = false
    var body: some View {
        Button { Knock.light(); model.channelPage = .init(channel: channel, catchup: true) } label: {
            HStack(spacing: 11) {
                LogoPlate(url: channel.logo, name: channel.name, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    ChannelName(name: channel.name, size: 15.5, tags: 0, lines: 2, taken: boxed ? 123 : 99)
                    UnderName(name: channel.name, text: "Last \(channel.catchupDays) day\(channel.catchupDays == 1 ? "" : "s")")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.dim)
            }
            .padding(.leading, boxed ? 9 : 12).padding(.trailing, boxed ? 15 : 12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if boxed { ListBox() } }
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .padding(.horizontal, boxed ? 12 : 0).padding(.vertical, boxed ? 3.5 : 0)
    }
}
