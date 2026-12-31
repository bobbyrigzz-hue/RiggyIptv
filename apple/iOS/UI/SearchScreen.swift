import SwiftUI

/// Goes through every name in the playlist on another thread, so typing never waits.
@MainActor final class SearchDesk: ObservableObject {
    struct Showing: Identifiable { let channel: Channel; let programme: Programme; var id: String { "\(channel.ref.id)|\(programme.start)" } }
    struct Found {
        var channels: [Channel] = [], movies: [Movie] = [], series: [Series] = [], showings: [Showing] = []
        var isEmpty: Bool { channels.isEmpty && movies.isEmpty && series.isEmpty && showings.isEmpty }
    }
    @Published private(set) var found = Found()
    /// What `found` belongs to.
    @Published private(set) var answered = ""
    /// Every name without accents and capitals, made once per playlist.
    private struct Index { var stamp = "", channels: [String] = [], movies: [String] = [], series: [String] = [] }
    private var names = Index()
    private var task: Task<Void, Never>?

    func look(for text: String, in model: AppModel) {
        task?.cancel()
        let words = Fmt.fold(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { found = Found(); answered = ""; return }
        let channels = model.liveShown.value?.channels ?? [], movies = model.moviesShown.value?.movies ?? [], series = model.seriesShown.value?.series ?? []
        let stamp = "\(channels.count)|\(movies.count)|\(series.count)|\(model.activePlaylist?.id ?? "")|\(channels.last?.ref.id ?? "")"
        let guide = model.epg.value, match = model.epgMatch, kept = names, now = nowMs()
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 110_000_000)
            if Task.isCancelled { return }
            let work = Task.detached(priority: .userInitiated) { Self.names(kept, stamp, words, channels, movies, series) }
            let first = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled, let first else { return }
            self.names = first.index
            var next = first.found
            next.showings = self.answered.isEmpty ? [] : self.found.showings.filter { s in words.allSatisfy { Fmt.fold(s.programme.title).contains($0) } }
            self.found = next; self.answered = text
            // Then what's on or coming up, which takes longer to go through.
            guard text.count >= 3, let guide else { return }
            let more = Task.detached(priority: .utility) { Self.showings(words, channels, guide, match, now) }
            let shows = await withTaskCancellationHandler { await more.value } onCancel: { more.cancel() }
            guard !Task.isCancelled, let shows, self.answered == text else { return }
            self.found.showings = shows
        }
    }

    nonisolated private static func names(_ kept: Index, _ stamp: String, _ words: [String], _ channels: [Channel], _ movies: [Movie], _ series: [Series]) -> (index: Index, found: Found)? {
        var n = kept
        if n.stamp != stamp {
            n = Index(stamp: stamp, channels: channels.map { Fmt.fold($0.name) }, movies: movies.map { Fmt.fold($0.name) }, series: series.map { Fmt.fold($0.name) })
        }
        if Task.isCancelled { return nil }
        var f = Found()
        f.channels = best(n.channels, words, 60).map { channels[$0] }.filter { !Names.isHeading($0.name) }
        f.movies = best(n.movies, words, 60).map { movies[$0] }
        f.series = best(n.series, words, 60).map { series[$0] }
        return Task.isCancelled ? nil : (n, f)
    }

    /// What's on now or in the next two days with these words in its title.
    nonisolated private static func showings(_ words: [String], _ channels: [Channel], _ guide: EpgData, _ match: [String: Int], _ now: Int) -> [Showing]? {
        var out: [Showing] = [], used = Set<Int>(), known: [Int32: Bool] = [:]
        for (i, c) in channels.enumerated() {
            if i % 128 == 0, Task.isCancelled { return nil }
            guard let n = match[c.id], used.insert(n).inserted else { continue }
            let here = guide.find(n, from: now, to: now + 48 * 3_600_000, known: &known) { t in let f = Fmt.fold(t); return words.allSatisfy { f.contains($0) } }
            for p in here { out.append(Showing(channel: c, programme: p)) }
            if out.count > 300 { break }
        }
        return Array(out.sorted { ($0.programme.start, $0.channel.number) < ($1.programme.start, $1.channel.number) }.prefix(20))
    }

    /// Places of the names with every word in them: those that begin with it first, then those with a word that does.
    nonisolated static func best(_ names: [String], _ words: [String], _ most: Int) -> [Int] {
        var top: [Int] = [], mid: [Int] = [], rest: [Int] = []
        let whole = words.joined(separator: " ")
        for (i, n) in names.enumerated() {
            if i % 4096 == 0, Task.isCancelled { return [] }
            guard words.allSatisfy({ n.contains($0) }) else { continue }
            if n.hasPrefix(whole) { top.append(i) }
            else if let r = n.range(of: whole), r.lowerBound > n.startIndex, !(n[n.index(before: r.lowerBound)].isLetter) { mid.append(i) }
            else { rest.append(i) }
            if top.count >= most { break }
        }
        return Array((top + mid + rest).prefix(most))
    }
}

/// Looks through the names of everything on a page, on another thread, so typing never waits.
@MainActor final class NameFinder<T>: ObservableObject {
    /// What was found, the nearest first; nil while nothing is looked for.
    @Published private(set) var found: [T]?
    /// What `found` belongs to.
    @Published private(set) var answered = ""
    /// Every name without accents and capitals, made once per list.
    private var names: [String] = [], stamp = ""
    private var task: Task<Void, Never>?

    func look(for text: String, in all: [T], stamp new: String, name: @escaping (T) -> String) {
        task?.cancel()
        let words = Fmt.fold(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { found = nil; answered = ""; return }
        let kept = stamp == new ? names : []
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 110_000_000)
            if Task.isCancelled { return }
            let work = Task.detached(priority: .userInitiated) { () -> ([String], [T]) in
                let n = kept.count == all.count ? kept : all.map { Fmt.fold(name($0)) }
                return (n, SearchDesk.best(n, words, 600).map { all[$0] })
            }
            let r = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            self.names = r.0; self.stamp = new
            self.found = r.1; self.answered = text
        }
    }
}

struct SearchScreen: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var desk = SearchDesk()
    @ObservedObject private var minute = Minute.shared
    @State private var text = ""
    @FocusState private var typing: Bool
    /// What was looked for before, newest first.
    @AppStorage("searches") private var kept = ""
    private var recent: [String] { kept.split(separator: "\n").map(String.init) }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            VStack(spacing: 0) {
                SearchField(text: $text, prompt: "Channels, movies, series", focus: $typing).onSubmit(keep)
                    .padding(.horizontal, Theme.pad).padding(.bottom, 10).zIndex(1)
                if text.isBlank { start } else { results }
            }
            .onChange(of: model.lookUp) { if let t = $0 { text = t; typing = false; model.lookUp = nil } }
            .onAppear {
                model.ensureMovies(); model.ensureSeries()
                if let t = model.lookUp { text = t; model.lookUp = nil; return }
                #if DEBUG
                if DemoMode.active { return }
                #endif
                typing = true
            }
            .onChange(of: text) { more = false; desk.look(for: $0, in: model) }
            .onChange(of: model.moviesShown.value?.movies.count) { _ in if !text.isBlank { desk.look(for: text, in: model) } }
            .onChange(of: model.seriesShown.value?.series.count) { _ in if !text.isBlank { desk.look(for: text, in: model) } }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .demoTyping)) { text = $0.object as? String ?? "" }
            #endif
        }
    }

    private func keep() {
        let t = text.trimmed
        guard t.count > 1 else { return }
        kept = ([t] + recent.filter { Fmt.fold($0) != Fmt.fold(t) }).prefix(8).joined(separator: "\n")
    }

    // MARK: before anything is typed

    private var start: some View {
        SoftScroll {
            VStack(alignment: .leading, spacing: 6) {
                if recent.isEmpty {
                    EmptyScene(art: "search", title: "Find anything", text: "A channel, a movie, a series, or what's on tonight.").frame(minHeight: 400)
                } else {
                    HStack {
                        Text("Recent").font(.wide(16, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("Clear") { kept = "" }.font(.system(size: 14, weight: .medium)).foregroundColor(Theme.dim).buttonStyle(.plain).frame(minHeight: 44)
                    }
                    ForEach(recent, id: \.self) { r in
                        Button { text = r; typing = false } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "clock").font(.system(size: 15)).foregroundColor(Theme.dim)
                                Text(r).font(.system(size: 16.5)).foregroundColor(.white).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.left").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
                            }
                            .frame(minHeight: 50).contentShape(Rectangle())
                            .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.06)).frame(height: 0.6) }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, Theme.pad).padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    // MARK: what was found

    @ViewBuilder private var results: some View {
        let f = desk.found
        if f.isEmpty {
            if desk.answered == text, !model.movies.isLoading, !model.series.isLoading {
                EmptyScene(art: "search", title: "Nothing called “\(text.trimmed)”", text: "Check the spelling, or try fewer letters.")
            } else {
                LoadingView(text: "Searching…")
            }
        } else {
            SoftScroll {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if !f.channels.isEmpty { channels(f.channels) }
                    if !f.movies.isEmpty {
                        part("Movies", f.movies.count) {
                            PosterRow(count: f.movies.count) { i in
                                DetailLink { FilmScreen(movie: f.movies[i]) } label: { PosterTile(name: f.movies[i].name, image: f.movies[i].poster, year: f.movies[i].year, rating: f.movies[i].rating, width: 112) }
                            }
                        }
                    }
                    if !f.series.isEmpty {
                        part("Series", f.series.count) {
                            PosterRow(count: f.series.count) { i in
                                DetailLink { SeriesPage(series: f.series[i]) } label: { PosterTile(name: f.series[i].name, image: f.series[i].poster, year: f.series[i].year, rating: f.series[i].rating, width: 112) }
                            }
                        }
                    }
                    if !f.showings.isEmpty { showings(f.showings) }
                }
                .padding(.top, 6).padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
            .simultaneousGesture(TapGesture().onEnded { keep() })
        }
    }

    private func part<V: View>(_ title: String, _ n: Int, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Heading(text: title, detail: n >= 60 ? "60+" : "\(n)").padding(.horizontal, Theme.pad)
            content()
        }
    }

    private func channels(_ list: [Channel]) -> some View {
        part("Channels", list.count) {
            VStack(spacing: 0) {
                ForEach(list.prefix(list.count > 7 && !more ? 6 : 60)) { c in ChannelLine(model: model, channel: c, context: list, pulse: model.rowPulse(minute.now)).frame(height: 64) }
                if list.count > 7 && !more {
                    Button("Show all \(list.count)") { withAnimation(.easeOut(duration: 0.2)) { more = true } }
                        .font(.system(size: 14.5, weight: .semibold)).foregroundColor(Theme.muted).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 46)
                }
            }
            .padding(.horizontal, 6)
        }
    }
    @State private var more = false

    private func showings(_ list: [SearchDesk.Showing]) -> some View {
        part("On TV", list.count) {
            VStack(spacing: 0) {
                ForEach(list) { s in
                    let now = nowMs(), on = s.programme.isOn(at: now)
                    Button {
                        if on { model.tapChannel(s.channel, context: [s.channel], beside: false) } else { model.channelPage = .init(channel: s.channel, catchup: false) }
                    } label: {
                        HStack(spacing: 12) {
                            LogoPlate(url: s.channel.logo, name: s.channel.name, size: 44)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(s.programme.title).font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                Text("\(on ? "Now" : Fmt.dayTime(s.programme.start, use24h: model.settings.use24h)) on \(Tidy.channel(s.channel.name).title)").font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1)
                                if on { Meter(value: s.programme.progress(at: now), height: 2.5) }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).frame(minHeight: 62).contentShape(Rectangle())
                    }
                    .buttonStyle(RowPress())
                }
            }
            .padding(.horizontal, 6)
        }
    }
}
