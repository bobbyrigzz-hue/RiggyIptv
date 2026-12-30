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
                    if live { ChannelName(name: e.title, size: 16) } else { Text(Tidy.film(e.title).title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(1) }
                    Text(live ? Tidy.group(e.subtitle).title : e.subtitle.plainFacts).font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1)
                    if e.progress > 0.01 && e.progress < 0.97 { Meter(value: e.progress, height: 2.5).frame(maxWidth: 220) }
                }
                Spacer(minLength: 0)
                Text(Fmt.clock(e.updatedAt, use24h: model.settings.use24h)).font(.system(size: 12.5)).monospacedDigit().foregroundColor(Theme.dim)
            }
            .padding(.horizontal, 8).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
    }
}

/// Everything saved on this device. Plays without internet.
struct DownloadsScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    @State private var throwing: DownloadRecord?

    var body: some View {
        if dl.records.isEmpty {
            EmptyScene(art: "download", title: "No downloads yet", text: "Open a movie or a series and tap Download to watch it without Wi-Fi or mobile data.",
                       actionTitle: model.activePlaylist == nil ? nil : "Choose a movie") { model.section = .movies }
        } else {
            SoftScroll {
                VStack(alignment: .leading, spacing: 14) {
                    storage
                    if dl.isBusy { Text("Downloads are fastest while this app is open. They go on when you leave it.").font(.system(size: 13)).foregroundColor(Theme.dim).padding(.horizontal, 8) }
                    LazyVStack(spacing: 2) { ForEach(dl.records) { row($0) } }
                }
                .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 40)
                .frame(maxWidth: 820).frame(maxWidth: .infinity)
            }
            // The phone would go to sleep, and then iOS takes over, which is slower.
            .onAppear { stayAwake() }.onDisappear { if model.player == nil { UIApplication.shared.isIdleTimerDisabled = false } }
            .onChange(of: dl.isBusy) { _ in stayAwake() }
            .confirmationDialog("Delete “\(throwing?.title ?? "")”?", isPresented: Binding(get: { throwing != nil }, set: { if !$0 { throwing = nil } }), titleVisibility: .visible) {
                Button("Delete download", role: .destructive) { if let t = throwing { dl.delete(t.ref) }; throwing = nil }
            }
        }
    }

    private func stayAwake() { if dl.isBusy { UIApplication.shared.isIdleTimerDisabled = true } else if model.player == nil { UIApplication.shared.isIdleTimerDisabled = false } }

    /// "43%, 12 MB/s, 3 min left"
    private func saving(_ r: DownloadRecord, _ p: Double) -> String {
        guard p >= 0 else { return "Starting…" }
        var all = ["\(Int(p * 100))%"]
        if let h = dl.haste[r.id] { if h.speed > 1000 { all.append(Lanes.speed(h.speed)) }; if let l = Lanes.left(h.left, at: h.speed) { all.append(l) } }
        return all.joined(separator: ", ")
    }

    /// How much room the downloads take, and how much is left.
    private var storage: some View {
        let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        let free = v?.volumeAvailableCapacityForImportantUsage ?? 0, whole = Int64(v?.volumeTotalCapacity ?? 0)
        let used = max(0, whole - free), mine = min(dl.totalBytes, used)
        func size(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(size(dl.totalBytes)).font(.wide(22, .bold)).foregroundStyle(Theme.metalText)
                Text("of downloads").font(.system(size: 14)).foregroundColor(Theme.dim)
                Spacer()
                if free > 0 { Text("\(size(free)) free").font(.system(size: 14)).foregroundColor(Theme.dim) }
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
        }
        .padding(17).lacquer(20)
    }

    private func row(_ r: DownloadRecord) -> some View {
        let p = dl.progress[r.id]
        return HStack(spacing: 4) {
            Button { Knock.light(); if r.isDone { model.playDownload(r) } else if p == nil && !r.isQueued { model.download(r.playItem) } } label: {
                HStack(spacing: 14) {
                    RemoteImage(url: r.image, placeholder: "film").frame(width: 58, height: 84).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Tidy.film(r.title).title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                        if !r.subtitle.isEmpty { Text(r.subtitle.plainFacts).font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1) }
                        if let p {
                            if p >= 0 { Meter(value: p, lit: true, height: 4) }
                            Text(saving(r, p)).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.muted)
                        } else if r.isQueued {
                            Text(dl.isHeld ? "Waits while you watch" : "In the queue").font(.system(size: 13)).foregroundColor(Theme.muted)
                        } else if r.isDone {
                            Text(ByteCountFormatter.string(fromByteCount: r.bytes, countStyle: .file)).font(.system(size: 13)).foregroundColor(Theme.dim)
                        } else if !r.failure.isEmpty {
                            Text(r.failure).font(.system(size: 13)).foregroundColor(r.waitingForNetwork == true ? Theme.muted : Theme.amber).lineLimit(3)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(8).contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            if p != nil || r.isQueued {
                Button { dl.cancel(r.ref) } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundColor(Theme.dim).frame(width: 44, height: 60).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Stop this download")
            } else {
                Button { throwing = r } label: { Image(systemName: "trash").font(.system(size: 15)).foregroundColor(Theme.dim).frame(width: 44, height: 60).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Delete \(r.title)")
            }
        }
    }
}
