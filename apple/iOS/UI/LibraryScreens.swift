import SwiftUI

// What's yours: favourites, what you've watched, and what's kept on the phone.

struct FavouritesScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    @State private var asking = false

    var body: some View {
        let all = model.visibleFavourites
        let channels = all.filter { $0.ref.kind == .live }, films = all.filter { $0.ref.kind == .movie }, shows = all.filter { $0.ref.kind == .series }
        if all.isEmpty {
            EmptyScene(art: "heart", title: "No favourites yet", text: "Tap the heart on a channel, a movie or a series and it's kept here.")
        } else {
            GeometryReader { g in
                SoftScroll {
                    VStack(alignment: .leading, spacing: 28) {
                        if !channels.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Heading(text: "Channels", detail: "\(channels.count)", more: channels.count > 1 ? { model.sorting = true } : nil, says: "Change the order", sign: "arrow.up.arrow.down")
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: g.size.width < 500 ? 124 : 190), spacing: 11)], spacing: 11) {
                                    ForEach(channels) { f in ChannelTile(entry: WatchEntry(ref: f.ref, title: f.title, subtitle: f.group, image: f.image)) }
                                }
                            }
                        }
                        if !films.isEmpty {
                            posters("Movies", films, g.size.width) { f in FilmScreen(movie: Movie(ref: f.ref, name: f.title, group: f.group, poster: f.image)) }
                        }
                        if !shows.isEmpty {
                            posters("Series", shows, g.size.width) { f in SeriesPage(series: Series(ref: f.ref, name: f.title, group: f.group, poster: f.image)) }
                        }
                        Button("Clear favourites") { asking = true }.buttonStyle(PillButtonStyle()).frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, Theme.pad).padding(.top, 6).padding(.bottom, 40)
                }
            }
            .confirmationDialog("Clear all \(all.count) favourites?", isPresented: $asking, titleVisibility: .visible) {
                Button("Clear favourites", role: .destructive) { model.clearFavourites() }
            }
        }
    }

    private func posters<D: View>(_ title: String, _ list: [Favourite], _ width: CGFloat, @ViewBuilder _ page: @escaping (Favourite) -> D) -> some View {
        let least = posterWidth(in: width)
        return VStack(alignment: .leading, spacing: 12) {
            Heading(text: title, detail: "\(list.count)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: least, maximum: least * 1.8), spacing: 13, alignment: .top)], spacing: 16) {
                ForEach(list) { f in DetailLink { page(f) } label: { PosterTile(name: f.title, image: f.image) } }
            }
        }
    }
}

/// The favourite channels, to be dragged into an order of their own. The next and the previous channel follow it, and so does a TV they're sent to.
struct SortSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var list: [Channel] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Your own order").font(.wide(22, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
                    Text("Drag a channel by the lines beside it. Next and previous channel follow this order.").font(.system(size: 14.5)).foregroundColor(Theme.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("Done") { dismiss() }.buttonStyle(PillButtonStyle(primary: true))
            }
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 14)
            List {
                ForEach(list, id: \.ref.key) { c in
                    HStack(spacing: 13) {
                        LogoPlate(url: c.logo, name: c.name, size: 38)
                        ChannelName(name: c.name, size: 16)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 46)
                    .listRowBackground(Color.clear).listRowSeparatorTint(.white.opacity(0.08))
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 12))
                }
                .onMove { from, to in list.move(fromOffsets: from, toOffset: to); Knock.chosen(); model.sortFavourites(list) }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).environment(\.editMode, .constant(.active))
        }
        .frame(maxWidth: 620).frame(maxWidth: .infinity)
        .background(FilmBackground())
        .onAppear { if list.isEmpty { list = model.favouriteChannels } }
    }
}

/// A channel you watch, with what's on it right now.
struct ChannelTile: View {
    @EnvironmentObject var model: AppModel
    let entry: WatchEntry
    var body: some View {
        let ch = model.channel(for: entry.ref)
        let now = ch.flatMap { model.nowNext($0).0 }
        let playing = model.player != nil && model.nowPlayingKey == entry.ref.key
        Button { Knock.light(); if playing { model.playerMini = false } else { model.playEntry(entry) } } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    LogoPlate(url: ch?.logo ?? entry.image, name: entry.title, size: 44)
                    Spacer(minLength: 0)
                    if playing { PlayingBars().frame(width: 15, height: 14).padding(.top, 4) }
                    else if let t = Tidy.channel(entry.title).mark { Tag(text: t).padding(.top, 2) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    // Room for a long name's second line, so tiles side by side are the same height.
                    ChannelName(name: entry.title, size: 14.5, tags: 0, lines: 2).frame(height: 32, alignment: .bottomLeading)
                    Text(now?.title ?? Tidy.group(entry.subtitle).title.ifBlank("Live")).font(.system(size: 12.5)).foregroundColor(Theme.dim).lineLimit(1)
                }
                Meter(value: now?.progress(at: nowMs()) ?? 0, lit: playing, height: 2.5).opacity(now == nil ? 0 : 1)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if playing { Chosen(radius: 18) } else { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.lacquer) } }
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .contextMenu { if let ch { ChannelActions(model: model, channel: ch, context: [ch]) } }
        .accessibilityLabel([entry.title, now?.title ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// Everything watched, by day.
struct RecentScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var asking = false

    var body: some View {
        let list = model.visibleHistory.sorted { $0.updatedAt > $1.updatedAt }
        if list.isEmpty {
            EmptyScene(art: "clock", title: "Nothing watched yet", text: "Channels, movies and episodes you watch appear here.")
        } else {
            let days = Dictionary(grouping: list) { Fmt.format($0.updatedAt, "yyyy-MM-dd") }
            SoftScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(days.keys.sorted(by: >), id: \.self) { k in
                        Text(title(days[k]?.first?.updatedAt ?? 0)).font(.wide(15, .bold)).foregroundStyle(Theme.metalText).padding(.top, 18).padding(.bottom, 8).padding(.leading, 8)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(days[k] ?? []) { row($0) }
                    }
                    Button("Clear history") { asking = true }.buttonStyle(PillButtonStyle()).frame(maxWidth: .infinity).padding(.top, 26)
                }
                .padding(.horizontal, 10).padding(.bottom, 40)
                .frame(maxWidth: 820).frame(maxWidth: .infinity)
            }
            .confirmationDialog("Clear everything you've watched?", isPresented: $asking, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) { model.clearHistory() }
            }
        }
    }

    private func title(_ ms: Int) -> String {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000)
        return Calendar.current.isDateInToday(d) ? "Today" : Calendar.current.isDateInYesterday(d) ? "Yesterday" : d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private func row(_ e: WatchEntry) -> some View {
        let live = e.ref.kind == .live
        return Button { Knock.light(); model.playEntry(e) } label: {
            HStack(spacing: 13) {
                if live || e.ref.kind == .catchup { LogoPlate(url: e.image, name: e.title, size: 50) }
                else {
                    RemoteImage(url: e.image, placeholder: "film").frame(width: 50, height: 70).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
                }
                VStack(alignment: .leading, spacing: 4) {
                    if live { ChannelName(name: e.title, size: 16) } else { Text(e.called.title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(1) }
                    Text(live ? Tidy.group(e.subtitle).title : e.called.detail).font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1)
                    if e.progress > 0.01 && e.progress < 0.97 { Meter(value: e.progress, height: 2.5).frame(maxWidth: 220) }
                }
                Spacer(minLength: 0)
                Text(Fmt.clock(e.updatedAt, use24h: model.settings.use24h)).font(.system(size: 12.5)).monospacedDigit().foregroundColor(Theme.dim)
            }
            .padding(.horizontal, 8).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .contextMenu {
            if live, let c = model.channel(for: e.ref) { ChannelActions(model: model, channel: c, context: [c]) }
            Button(role: .destructive) { model.forget(e) } label: { Label("Remove from this list", systemImage: "trash") }
        }
    }
}

/// Everything saved on this device. Plays without internet. The episodes of a series are one line that opens.
struct DownloadsScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    @State private var asking: Question?
    /// Which series were opened or closed by hand.
    @State private var opened: [String: Bool] = [:]

    /// What's to be thrown away or stopped, asked once more.
    private struct Question { var title: String, text = "", answers: [Answer] }
    private struct Answer { var title: String, act: () -> Void }

    private enum Line: Identifiable {
        case film(DownloadRecord), series(KeptLine, open: Bool), season(Int, of: String), episode(DownloadRecord), foot(KeptLine)
        var id: String {
            switch self {
            case .film(let r), .episode(let r): return r.id
            case .series(let l, _): return l.id
            case .season(let n, let s): return "\(s) season \(n)"
            case .foot(let l): return l.id + " foot"
            }
        }
    }

    var body: some View {
        if dl.records.isEmpty {
            EmptyScene(art: "download", title: "No downloads yet", text: "Open a movie or a series and tap Download to watch it without Wi-Fi or mobile data. Programmes from catch-up can be kept too.",
                       actionTitle: model.activePlaylist == nil ? nil : "Choose a movie") { model.section = .movies }
        } else {
            let far = Dictionary(model.history.map { ($0.ref.key, $0.progress) }, uniquingKeysWith: max), over = Kept.watched(dl.records, model.history)
            SoftScroll {
                VStack(alignment: .leading, spacing: 14) {
                    storage(over)
                    if dl.isBusy { Text("Downloads are fastest while this app is open. They go on when you leave it.").font(.system(size: 13)).foregroundColor(Theme.dim).padding(.horizontal, 8) }
                    LazyVStack(spacing: 2) {
                        ForEach(lines) { l in
                            switch l {
                            case .film(let r): film(r, far[r.id] ?? 0)
                            case .series(let l, let open): series(l, open)
                            case .season(let n, _):
                                Text(n == 0 ? "Specials" : "Season \(n)").font(.wide(13.5, .bold)).foregroundStyle(Theme.metalText).accessibilityAddTraits(.isHeader)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 80).padding(.top, 12).padding(.bottom, 2)
                            case .episode(let r): episode(r, far[r.id] ?? 0)
                            case .foot(let l): foot(l, over.filter { $0.parentId == l.id })
                            }
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 40)
                .frame(maxWidth: 820).frame(maxWidth: .infinity)
            }
            // The phone would go to sleep, and then iOS takes over, which is slower.
            .onAppear { stayAwake() }.onDisappear { if model.player == nil { UIApplication.shared.isIdleTimerDisabled = false } }
            .onChange(of: dl.isBusy) { _ in stayAwake() }
            .confirmationDialog(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { q in
                ForEach(q.answers.indices, id: \.self) { i in Button(q.answers[i].title, role: .destructive) { withAnimation(.easeOut(duration: 0.25)) { q.answers[i].act() } } }
            } message: { q in if !q.text.isEmpty { Text(q.text) } }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { _ in for l in Kept.lines(dl.records) { opened[l.id] = true } }
            #endif
        }
    }

    /// Films, and series with the episodes of those that are open. One that's alone on the page is open from the start.
    private var lines: [Line] {
        let all = Kept.lines(dl.records)
        return all.flatMap { l -> [Line] in
            guard !l.series.isEmpty else { return l.records.map(Line.film) }
            guard opened[l.id] ?? (all.count == 1) else { return [.series(l, open: false)] }
            let seasons = l.records.map { Kept.place($0)?.season ?? 0 }, many = Set(seasons).count > 1
            var out: [Line] = [.series(l, open: true)]
            for (i, r) in l.records.enumerated() {
                if many, i == 0 || seasons[i] != seasons[i - 1] { out.append(.season(seasons[i], of: l.id)) }
                out.append(.episode(r))
            }
            return out + [.foot(l)]
        }
    }

    private func stayAwake() { if dl.isBusy { UIApplication.shared.isIdleTimerDisabled = true } else if model.player == nil { UIApplication.shared.isIdleTimerDisabled = false } }
    private func size(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
    private func size(_ all: [DownloadRecord]) -> String { size(all.reduce(0) { $0 + $1.bytes }) }
    private func count(_ n: Int, _ what: String = "episode") -> String { "\(n) \(what)\(n == 1 ? "" : "s")" }

    /// How much room the downloads take, and how much is left. And what of it could go.
    private func storage(_ over: [DownloadRecord]) -> some View {
        let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        let free = v?.volumeAvailableCapacityForImportantUsage ?? 0, whole = Int64(v?.volumeTotalCapacity ?? 0)
        let used = max(0, whole - free), mine = min(dl.totalBytes, used)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(size(dl.totalBytes)).font(.wide(22, .bold)).foregroundStyle(Theme.metalText).lineLimit(1).fixedSize()
                Text("of downloads").font(.system(size: 14)).foregroundColor(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if free > 0 { Text("\(free > 10_000_000_000 ? "\(free / 1_000_000_000) GB" : size(free)) free").font(.system(size: 14)).foregroundColor(Theme.dim).lineLimit(1).fixedSize() }
            }
            if whole > 0 {
                GeometryReader { g in
                    let w = g.size.width
                    HStack(spacing: 2) {
                        Capsule().fill(Theme.accentBright).frame(width: max(5, w * CGFloat(mine) / CGFloat(whole)))
                        Capsule().fill(.white.opacity(0.32)).frame(width: max(0, w * CGFloat(used - mine) / CGFloat(whole)))
                        Capsule().fill(.white.opacity(0.10))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }
            if !over.isEmpty {
                HStack(spacing: 10) {
                    Text("Already watched: \(size(over))").font(.system(size: 14)).foregroundColor(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Button {
                        Knock.light()
                        asking = Question(title: "Delete what you've watched?", text: over.count > 4 ? "" : over.map { called($0) }.joined(separator: "\n"),
                                          answers: [Answer(title: "Delete \(count(over.count, "download"))") { dl.delete(over.map(\.ref)) }])
                    } label: {
                        Text("Delete").font(.system(size: 14, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 14).frame(minHeight: 32)
                            .background(Capsule().fill(.white.opacity(0.10))).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Delete what you've watched")
                }
                .padding(.vertical, -8)
            }
        }
        .padding(17).lacquer(20)
    }

    private func called(_ r: DownloadRecord) -> String { r.ref.kind == .episode && !r.subtitle.isEmpty ? r.subtitle.plainFacts : r.ref.kind == .catchup ? r.title : Tidy.film(r.title).title }

    // MARK: lines

    private func picture(_ url: String) -> some View {
        RemoteImage(url: url, placeholder: "film").frame(width: 58, height: 84).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
    }

    /// Watches it, or fetches it again after it went wrong.
    private func touched(_ r: DownloadRecord) {
        Knock.light()
        if r.isDone { model.playDownload(r) } else if dl.progress[r.id] == nil && !r.isQueued { model.download(r.playItem) }
    }

    /// How far it is: on its way here, or watched.
    @ViewBuilder private func state(_ r: DownloadRecord, _ seen: Double) -> some View {
        if let p = dl.progress[r.id] {
            if p >= 0 { Meter(value: p, lit: true, height: 4) }
            Text(dl.saying(r.id)).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.muted)
        } else if r.isQueued {
            Text(dl.isHeld ? "Waits while you watch" : "In the queue").font(.system(size: 13)).foregroundColor(Theme.muted)
        } else if r.isDone {
            Text(size(r.bytes) + (r.minutes.map { ", only the first \($0) min came" } ?? "") + (seen > 0.95 ? ", watched" : "")).font(.system(size: 13)).foregroundColor(Theme.dim)
            if seen > 0.01 && seen <= 0.95 { Meter(value: seen, height: 2.5).frame(maxWidth: 220) }
        } else if !r.failure.isEmpty {
            Text(r.failure).font(.system(size: 13)).foregroundColor(r.waitingForNetwork == true ? Theme.muted : Theme.amber).lineLimit(3)
        }
    }

    @ViewBuilder private func end(_ r: DownloadRecord) -> some View {
        if dl.progress[r.id] != nil || r.isQueued {
            Button { dl.cancel(r.ref) } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundColor(Theme.dim).frame(width: 44, height: 52).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Stop downloading \(called(r))")
        } else {
            Button { asking = Question(title: "Delete “\(r.title)”?", answers: [Answer(title: "Delete download") { dl.delete(r.ref) }]) } label: {
                Image(systemName: "trash").font(.system(size: 15)).foregroundColor(Theme.dim).frame(width: 44, height: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Delete \(called(r))")
        }
    }

    private func film(_ r: DownloadRecord, _ seen: Double) -> some View {
        HStack(spacing: 4) {
            Button { touched(r) } label: {
                let tape = r.ref.kind == .catchup
                HStack(spacing: 14) {
                    if tape { LogoPlate(url: r.image, name: r.subtitle.before(","), size: 58) } else { picture(r.poster ?? r.image) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(tape ? r.title : Tidy.film(r.title).title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                        if !r.subtitle.isEmpty { Text(r.subtitle.plainFacts).font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(tape ? 2 : 1) }
                        state(r, seen)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(8).contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            end(r)
        }
    }

    private func series(_ l: KeptLine, _ open: Bool) -> some View {
        let there = l.records.filter(\.isDone).count, all = l.records.count, now = l.records.first { dl.progress[$0.id] != nil }
        return Button { Knock.light(); withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) { opened[l.id] = !open } } label: {
            HStack(spacing: 14) {
                picture(l.poster)
                VStack(alignment: .leading, spacing: 5) {
                    Text(Tidy.film(l.series).title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                    Text(there == all ? "\(count(all)), \(size(l.bytes))" : there == 0 ? count(all) : "\(there) of \(count(all)), \(size(l.bytes))")
                        .font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim).lineLimit(1)
                    // (Open, its episodes say it themselves.)
                    if let r = now ?? l.records.first(where: { !$0.isDone }), !open {
                        if let p = dl.progress[r.id] {
                            if p >= 0 { Meter(value: p, lit: true, height: 4) }
                            Text((Kept.place(r).map { "S\($0.season) E\($0.number): " } ?? "") + dl.saying(r.id)).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.muted).lineLimit(1).minimumScaleFactor(0.85)
                        } else { state(r, 0) }
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.dim).rotationEffect(.degrees(open ? 180 : 0)).frame(width: 44, height: 52)
            }
            .padding(.leading, 8).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .accessibilityHint(open ? "Closes the list of its episodes" : "Shows its episodes")
    }

    private func episode(_ r: DownloadRecord, _ seen: Double) -> some View {
        let p = Kept.place(r)
        return HStack(spacing: 4) {
            Button { touched(r) } label: {
                HStack(spacing: 14) {
                    Text(p.map { "\($0.number)" } ?? "–").font(.wide(19, .bold)).foregroundStyle(Theme.metalText).opacity(seen > 0.95 ? 0.45 : 1).lineLimit(1).minimumScaleFactor(0.6).frame(width: 58)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Tidy.episode(r.title, of: p?.series ?? "", number: p?.number ?? 0)).font(.system(size: 15.5, weight: .semibold)).foregroundColor(seen > 0.95 ? Theme.muted : .white).lineLimit(2)
                        state(r, seen)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44).padding(.horizontal, 8).padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            end(r)
        }
        .transition(.opacity)
    }

    /// Under a series' episodes: what can be done with all of them.
    private func foot(_ l: KeptLine, _ over: [DownloadRecord]) -> some View {
        let left = l.records.filter { !$0.isDone }, name = Tidy.film(l.series).title
        let id = l.id.components(separatedBy: "|").dropFirst(2).joined(separator: "|")
        return HStack(spacing: 18) {
            if let r = l.records.first, !id.isEmpty, model.playlists.contains(where: { $0.id == r.ref.playlistId }) {
                NavigationLink { SeriesPage(series: Series(ref: MediaRef(playlistId: r.ref.playlistId, kind: .series, id: id), name: l.series, group: "", poster: l.poster)) } label: { small("More episodes") }
                    .buttonStyle(.plain)
            }
            if !left.isEmpty {
                Button { asking = Question(title: "Stop downloading “\(name)”?", text: "What's there already stays.", answers: [Answer(title: "Stop the other \(count(left.count))") { dl.cancel(left.map(\.ref)) }]) } label: { small("Stop") }
                    .buttonStyle(.plain)
            }
            Button {
                var a = [Answer(title: "Delete all \(count(l.records.count))") { dl.delete(l.records.map(\.ref)) }]
                if !over.isEmpty, over.count < l.records.count { a.insert(Answer(title: "Delete the \(over.count == 1 ? "one" : "\(over.count)") you've watched") { dl.delete(over.map(\.ref)) }, at: 0) }
                asking = Question(title: "Delete “\(name)”?", answers: a)
            } label: { small("Delete") }
                .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .padding(.leading, 80).padding(.bottom, 12)
        .transition(.opacity)
    }
    private func small(_ s: String) -> some View { Text(s).font(.system(size: 13.5, weight: .semibold)).foregroundColor(Theme.dim).frame(minHeight: 44).contentShape(Rectangle()) }
}
