import SwiftUI

// Films and series: the wall of posters, and a page for each of them.

/// A poster with its name. The kind of picture and how much has been seen are on the poster itself.
struct PosterTile: View {
    let name: String
    let image: String
    var year = ""
    var rating = ""
    var seen = 0.0
    /// A fixed width for rows; walls fill their columns.
    var width: CGFloat?

    var body: some View {
        let p = Tidy.film(name)
        let y = year.ifBlank(p.year)
        let stars = Double(rating).flatMap { $0 > 0 ? String(format: "%.1f", $0) : nil }
        VStack(alignment: .leading, spacing: 7) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay(RemoteImage(url: image, placeholder: "film", title: p.title))
                .background(Theme.panel2)
                .overlay(alignment: .topTrailing) {
                    if let q = p.tags.first, q != "HD", q != "SD", q != "FHD" { Tag(text: q, strong: true).background(RoundedRectangle(cornerRadius: 3.5).fill(.black.opacity(0.62))).padding(6) }
                }
                .overlay(alignment: .bottom) {
                    if seen > 0.01 && seen < 0.97 {
                        Meter(value: seen, lit: true, height: 3).padding(7)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).frame(height: 40), alignment: .bottom)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05), .white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title).font(.system(size: 13, weight: .medium)).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 7) {
                    if !y.isBlank { Text(y) }
                    if let stars { HStack(spacing: 2.5) { Image(systemName: "star.fill").font(.system(size: 8)); Text(stars) } }
                }
                .font(.system(size: 11.5)).monospacedDigit().foregroundColor(Theme.dim).lineLimit(1).frame(height: 14)
            }
            // Room for two lines, so the rows of a wall line up.
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([p.title, y, stars.map { "rated \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// The least a poster is wide on a wall this wide. Two always hang side by side, on the smallest phone too.
func posterWidth(in wall: CGFloat) -> CGFloat { wall < 250 ? 80 : wall < 420 ? 94 : wall < 700 ? 116 : 146 }

/// The wall. It's only gone through again when what hangs on it changes.
struct PosterWall<Tile: View, Top: View>: View, Equatable {
    let count: Int
    let stamp: String
    let pulse: String
    let width: CGFloat
    @ViewBuilder let tile: (Int) -> Tile
    /// What stands over the posters and scrolls with them; `pulse` tells when that changes too.
    @ViewBuilder let top: () -> Top
    nonisolated static func == (a: Self, b: Self) -> Bool { a.stamp == b.stamp && a.pulse == b.pulse && a.count == b.count && abs(a.width - b.width) < 1 }

    var body: some View {
        let least = posterWidth(in: width)
        SoftScroll {
            VStack(spacing: 0) {
                top()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: least, maximum: least * 1.8), spacing: 13, alignment: .top)], spacing: 17) {
                    ForEach(0..<count, id: \.self) { i in tile(i).inGrid() }
                }
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 30)
            }
        }
        .id(stamp)
    }
}

extension PosterWall where Top == EmptyView {
    init(count: Int, stamp: String, pulse: String, width: CGFloat, @ViewBuilder tile: @escaping (Int) -> Tile) {
        self.init(count: count, stamp: stamp, pulse: pulse, width: width, tile: tile) { EmptyView() }
    }
}

/// A film on the wall, and how much of it has been seen.
struct FilmTile: View {
    let movie: Movie
    var seen = 0.0
    var body: some View { DetailLink { FilmScreen(movie: movie) } label: { PosterTile(name: movie.name, image: movie.poster, year: movie.year, rating: movie.rating, seen: seen) } }
}
struct SeriesTile: View {
    let series: Series
    var body: some View { DetailLink { SeriesPage(series: series) } label: { PosterTile(name: series.name, image: series.poster, year: series.year, rating: series.rating) } }
}

/// What was found by its name, and over it whatever else belongs there (the "Simple list" puts the categories with that name there).
struct FoundWall<T, Tile: View, Top: View>: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var finder: NameFinder<T>
    let noun: String
    /// How many categories were found, and what tells that `top` has changed.
    let categories: Int
    let pulse: String
    @ViewBuilder let tile: (T) -> Tile
    @ViewBuilder let top: () -> Top
    var body: some View {
        let items = finder.found ?? []
        GeometryReader { g in
            if finder.found == nil { PosterShimmer(width: g.size.width) }
            else if items.isEmpty, categories == 0 {
                MessageView(icon: "magnifyingglass", title: "Nothing found", text: "No \(noun) and no category has “\(finder.answered.trimmed)” in its name. Fewer letters find more.", art: "search")
            } else {
                PosterWall(count: items.count, stamp: "found \(finder.answered)", pulse: "\(pulse)|\(model.settings.tidyNames)", width: g.size.width, tile: { tile(items[$0]) }, top: top).equatable()
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }
}

extension AppModel {
    /// How far each thing has been watched.
    var seen: [String: Double] { Dictionary(history.map { ($0.ref.key, $0.progress) }, uniquingKeysWith: { a, _ in a }) }
}

struct FilmsScreen: View {
    @EnvironmentObject var model: AppModel
    /// Only what's in the chosen category: the "Simple list" has the categories and the search on a page of their own.
    var inside = false
    @StateObject private var shelf = Shelf<Movie>()
    @StateObject private var finder = NameFinder<Movie>()
    private var group: String { model.lastGroup[.movies] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.moviesShown, loadingText: "Loading movies…", retry: { model.ensureMovies(force: true) }) { lib in
                let key = "\(group)|\(model.vodSort.rawValue)|\(lib.movies.count)|\(lib.movies.first?.ref.id ?? "")|\(lib.movies.last?.ref.id ?? "")" + (group == AppModel.favouritesGroup ? "|\(model.favourites.count)" : "")
                VStack(spacing: 0) {
                    if !inside { LookField(section: .movies, beside: false).padding(.horizontal, 12).padding(.bottom, 8) }
                    GeometryReader { g in
                        // What's found has the whole page to itself.
                        let rail: CGFloat = inside || finder.found != nil ? 0 : g.size.width > 900 ? 232 : g.size.width > 600 ? 178 : 104
                        HStack(spacing: 0) {
                            if rail > 0 { CategoryRail(groups: lib.groups, selected: model.groupBinding(.movies), section: .movies, width: rail) }
                            wall(g.size.width - rail).frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .onAppear { fill(lib, key); look(lib, model.looking) }
                .onChange(of: key) { k in fill(lib, k) }
                .onChange(of: model.looking) { look(lib, $0) }
                .onChange(of: lib.movies.count) { _ in look(lib, model.looking) }
                .scrollDismissesKeyboard(.immediately)
            }
            .onAppear { model.ensureMovies() }
        }
    }

    private func fill(_ lib: VodLibrary, _ key: String) {
        let g = group, whole = g == AppModel.all, order = model.vodSort, all = lib.movies
        if g == AppModel.favouritesGroup {
            // (As they are in the list, with their year and rating, if they're still there.)
            let mine = model.visibleFavourites.filter { $0.ref.kind == .movie }
            shelf.want(key) {
                let keys = Set(mine.map(\.ref.key)), here = Dictionary(all.lazy.filter { keys.contains($0.ref.key) }.map { ($0.ref.key, $0) }, uniquingKeysWith: { a, _ in a })
                return mine.reversed().map { here[$0.ref.key] ?? Movie(ref: $0.ref, name: $0.title, group: $0.group, poster: $0.image) }
            }
            return
        }
        shelf.want(key) { order.apply(whole ? all : all.filter { $0.isIn(g) }, added: { $0.added }, rating: { $0.rating }, name: { $0.name }) }
    }

    private func look(_ lib: VodLibrary, _ text: String) {
        if inside { return }
        finder.look(for: text, in: lib.movies, stamp: "\(lib.movies.count)|\(lib.movies.first?.ref.key ?? "")|\(lib.movies.last?.ref.id ?? "")") { $0.name }
    }

    @ViewBuilder private func wall(_ width: CGFloat) -> some View {
        let items = finder.found ?? shelf.items
        if let found = finder.found, found.isEmpty {
            MessageView(icon: "magnifyingglass", title: "Nothing found", text: "No movie has “\(finder.answered.trimmed)” in its name. Fewer letters find more.", art: "search")
        } else if shelf.key.isEmpty && finder.found == nil {
            PosterShimmer(width: width)
        } else if items.isEmpty {
            if group == AppModel.favouritesGroup { MessageView(icon: "heart", title: "No favourite movies yet", text: "Open a movie and tap the heart, and it's kept here.", art: "heart") }
            else { MessageView(icon: "film", title: "No movies here", text: "Your provider doesn't list any movies in this category.", art: "reel") }
        } else {
            let seen = model.seen
            PosterWall(count: items.count, stamp: finder.found == nil ? shelf.key : "found \(finder.answered)", pulse: "\(model.history.count)|\(model.history.first?.ref.id ?? "")|\(model.settings.tidyNames)", width: width) { i in
                FilmTile(movie: items[i], seen: seen[items[i].ref.key] ?? 0)
            }
            .equatable()
        }
    }
}

struct SeriesScreen: View {
    @EnvironmentObject var model: AppModel
    /// See FilmsScreen.
    var inside = false
    @StateObject private var shelf = Shelf<Series>()
    @StateObject private var finder = NameFinder<Series>()
    private var group: String { model.lastGroup[.series] ?? AppModel.all }

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.seriesShown, loadingText: "Loading series…", retry: { model.ensureSeries(force: true) }) { lib in
                let key = "\(group)|\(model.vodSort.rawValue)|\(lib.series.count)|\(lib.series.first?.ref.id ?? "")|\(lib.series.last?.ref.id ?? "")" + (group == AppModel.favouritesGroup ? "|\(model.favourites.count)" : "")
                VStack(spacing: 0) {
                    if !inside { LookField(section: .series, beside: false).padding(.horizontal, 12).padding(.bottom, 8) }
                    GeometryReader { g in
                        let rail: CGFloat = inside || finder.found != nil ? 0 : g.size.width > 900 ? 232 : g.size.width > 600 ? 178 : 104
                        HStack(spacing: 0) {
                            if rail > 0 { CategoryRail(groups: lib.groups, selected: model.groupBinding(.series), section: .series, width: rail) }
                            wall(g.size.width - rail).frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .onAppear { fill(lib, key); look(lib, model.looking) }
                .onChange(of: key) { k in fill(lib, k) }
                .onChange(of: model.looking) { look(lib, $0) }
                .onChange(of: lib.series.count) { _ in look(lib, model.looking) }
                .scrollDismissesKeyboard(.immediately)
            }
            .onAppear { model.ensureSeries() }
        }
    }

    private func fill(_ lib: SeriesLibrary, _ key: String) {
        let g = group, whole = g == AppModel.all, order = model.vodSort, all = lib.series
        if g == AppModel.favouritesGroup {
            let mine = model.visibleFavourites.filter { $0.ref.kind == .series }
            shelf.want(key) {
                let keys = Set(mine.map(\.ref.key)), here = Dictionary(all.lazy.filter { keys.contains($0.ref.key) }.map { ($0.ref.key, $0) }, uniquingKeysWith: { a, _ in a })
                return mine.reversed().map { here[$0.ref.key] ?? Series(ref: $0.ref, name: $0.title, group: $0.group, poster: $0.image) }
            }
            return
        }
        shelf.want(key) { order.apply(whole ? all : all.filter { $0.isIn(g) }, added: { $0.added }, rating: { $0.rating }, name: { $0.name }) }
    }

    private func look(_ lib: SeriesLibrary, _ text: String) {
        if inside { return }
        finder.look(for: text, in: lib.series, stamp: "\(lib.series.count)|\(lib.series.first?.ref.key ?? "")|\(lib.series.last?.ref.id ?? "")") { $0.name }
    }

    @ViewBuilder private func wall(_ width: CGFloat) -> some View {
        let items = finder.found ?? shelf.items
        if let found = finder.found, found.isEmpty {
            MessageView(icon: "magnifyingglass", title: "Nothing found", text: "No series has “\(finder.answered.trimmed)” in its name. Fewer letters find more.", art: "search")
        } else if shelf.key.isEmpty && finder.found == nil {
            PosterShimmer(width: width)
        } else if items.isEmpty {
            if group == AppModel.favouritesGroup { MessageView(icon: "heart", title: "No favourite series yet", text: "Open a series and tap the heart, and it's kept here.", art: "heart") }
            else { MessageView(icon: "play.rectangle.on.rectangle", title: "No series here", text: "Your provider doesn't list any series in this category.", art: "tv") }
        } else {
            PosterWall(count: items.count, stamp: finder.found == nil ? shelf.key : "found \(finder.answered)", pulse: "\(model.settings.tidyNames)", width: width) { i in
                SeriesTile(series: items[i])
            }
            .equatable()
        }
    }
}

/// Where posters will be.
struct PosterShimmer: View {
    var width: CGFloat = 300
    var body: some View {
        let least = posterWidth(in: width)
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: least, maximum: least * 1.8), spacing: 13, alignment: .top)], spacing: 17) {
                ForEach(0..<18, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        Shimmer().aspectRatio(2 / 3, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        Shimmer().frame(height: 10).clipShape(Capsule()).padding(.trailing, 18)
                        Shimmer().frame(width: 40, height: 8).clipShape(Capsule())
                    }
                }
            }
            .padding(12)
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore).accessibilityLabel("Loading")
    }
}

// MARK: a film's page

private struct PageMarginKey: EnvironmentKey { static let defaultValue: CGFloat = Theme.pad }
extension EnvironmentValues {
    /// How far from the edge the things on a page begin: rows that run from edge to edge start in line with the rest.
    var pageMargin: CGFloat { get { self[PageMarginKey.self] } set { self[PageMarginKey.self] = newValue } }
}

/// The picture, the poster and the words of a film's or series' page.
private struct TitlePage<Words: View, Below: View>: View {
    let backdrop: String
    let poster: String
    let title: String
    @ViewBuilder let words: (Bool) -> Words
    @ViewBuilder let below: (CGFloat) -> Below

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > 560
            // With something playing above it (the "Simple list") the button is still to be seen.
            let short = !wide && g.size.height < 620
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    FilmHero(image: backdrop, poster: poster, short: short)
                    Group {
                        if wide {
                            HStack(alignment: .top, spacing: 30) {
                                art(min(230, g.size.width * 0.27))
                                VStack(alignment: .leading, spacing: 15) { heading(false); words(false) }.frame(maxWidth: 680, alignment: .leading)
                                Spacer(minLength: 0)
                            }
                        } else {
                            VStack(spacing: short ? 11 : 15) { art(short ? 100 : 148).padding(.bottom, 4); heading(true); words(true) }.frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, wide ? 26 : Theme.pad)
                    .padding(.top, wide ? -150 : short ? -164 : -196)
                    below(g.size.width).padding(.top, 26).environment(\.pageMargin, wide ? 26 : Theme.pad)
                }
                .padding(.bottom, 40)
                .frame(width: g.size.width)
            }
            .coordinateSpace(name: "page")
        }
        .ignoresSafeArea(edges: .top)
    }

    private func art(_ w: CGFloat) -> some View {
        RemoteImage(url: poster, placeholder: "film", title: title).frame(width: w, height: w * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).modifier(Tilting(radius: 16))
            .accessibilityHidden(true)
    }

    private func heading(_ middle: Bool) -> some View {
        Text(title).font(.wide(middle ? 24 : 30, .bold)).foregroundColor(.white).lineLimit(3).minimumScaleFactor(0.65)
            .multilineTextAlignment(middle ? .center : .leading).fixedSize(horizontal: false, vertical: true)
            .shadow(color: .black.opacity(0.6), radius: 8, y: 2)
            .accessibilityAddTraits(.isHeader)
    }
}

@MainActor private func genres(_ e: MediaExtras, or group: String) -> String {
    let g = e.genre.split(whereSeparator: { $0 == "," || $0 == "/" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(2)
    return g.isEmpty ? Tidy.group(group).title : g.joined(separator: ", ")
}

/// The story, a few lines of it until it's tapped.
struct Story: View {
    let text: String
    var middle = false
    @State private var whole = false
    var body: some View {
        Text(text).font(.system(size: 16)).foregroundColor(Theme.muted).lineSpacing(3.5).lineLimit(whole ? nil : 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { whole.toggle() } }
            .accessibilityHint(whole ? "" : "Tap to read all of it")
    }
}

/// Who made it and who's in it.
struct Credits: View {
    let extras: MediaExtras
    /// "2025-03-14" as people write it.
    private static func day(_ s: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10))).map { $0.formatted(.dateTime.day().month(.wide).year()) } ?? s
    }
    var body: some View {
        let rows = [("Cast", extras.cast), ("Director", extras.director), ("Country", extras.country), ("Released", Self.day(extras.released))].filter { !$0.1.isBlank }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows, id: \.0) { r in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(r.0).font(.system(size: 14)).foregroundColor(Theme.dim).frame(width: 70, alignment: .leading)
                        Text(r.1).font(.system(size: 14.5)).foregroundColor(Theme.muted).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.6) }
                }
            }
        }
    }
}

struct FilmScreen: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL
    let movie: Movie
    /// The same film in every kind of picture that the provider has it in (see Versions), and the one of them that was chosen.
    @State private var versions: [FilmVersion] = []
    @State private var other: Movie?
    @State private var choosing = false

    var body: some View {
        let m = shown
        let p = Tidy.film(m.name)
        let item = item(m)
        let resume = model.resumePosition(item)
        let entry = model.history.first { $0.ref.key == m.ref.key }
        TitlePage(backdrop: m.extras.backdrop, poster: m.poster, title: p.title) { middle in
            Facts(rating: m.rating, items: [m.year.ifBlank(p.year), m.extras.runtime], age: m.extras.ageRating, tags: Array(p.tags.prefix(2)))
            Text(genres(m.extras, or: m.group)).font(.system(size: 14)).foregroundColor(Theme.dim).lineLimit(1).padding(.top, -7)
            VStack(spacing: 10) {
                BigButton(icon: "play.fill", title: resume > 0 ? "Resume" : "Play", detail: resume > 0 ? left(entry) : "", progress: resume > 0 ? entry?.progress ?? 0 : 0) { model.playMovie(m) }
                HStack(alignment: .top, spacing: 4) {
                    let saved = model.isFavourite(m.ref)
                    ActionButton(icon: saved ? "heart.fill" : "heart", label: saved ? "Saved" : "Favourite", on: saved) { model.toggleFavourite(m) }
                    DownloadAction(item: item, size: model.weight(m), choose: versions.isEmpty ? nil : { choosing = true })
                        .confirmationDialog("Which quality do you want?", isPresented: $choosing, titleVisibility: .visible) {
                            ForEach(versions) { v in Button(called(v)) { change(to: v); model.download(self.item(v.movie)) } }
                        } message: { Text("A lower one is here sooner and takes less room.") }
                    if !versions.isEmpty {
                        Menu {
                            Section("This film in") {
                                ForEach(versions) { v in
                                    Button { Knock.chosen(); change(to: v) } label: { if v.id == m.id { Label(called(v), systemImage: "checkmark") } else { Text(called(v)) } }
                                }
                            }
                        } label: { ActionFace(icon: "rectangle.stack", label: "Quality", word: p.tags.first { $0 == "4K" || $0 == "8K" || $0 == "FHD" || $0 == "HD" || $0 == "SD" } ?? "") }
                            .accessibilityLabel("Quality, now \(versions.first { $0.id == m.id }?.called ?? "")")
                    }
                    if let u = m.extras.trailerUrl { ActionButton(icon: "play.rectangle", label: "Trailer") { openURL(u) } }
                    if resume > 0 { ActionButton(icon: "arrow.counterclockwise", label: "Start over") { model.open([item], index: 0, startAt: 0) } }
                }
            }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity, alignment: middle ? .center : .leading)
            Story(text: m.plot.ifBlank("No description from your provider."))
            Credits(extras: m.extras)
        } below: { _ in
            MoreFilms(like: movie)
        }
        .onAppear { model.ensureMovieInfo(movie) }
        .task(id: m.id) {
            // Whoever stays on the page a moment may want to know.
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if !Task.isCancelled { await model.weigh(m) }
        }
        .task(id: movie.id) {
            guard versions.isEmpty, let all = model.moviesShown.value?.movies else { return }
            let m = movie, found = await Task.detached(priority: .userInitiated) { Versions.of(m, in: all) }.value.filter { !model.isRestricted($0.movie.ref) }
            guard !Task.isCancelled, found.count > 1 else { return }
            versions = found
            // How big each of them is.
            for v in found { model.ensureMovieInfo(v.movie) }
            // One that's on the phone already, or on its way.
            if DownloadManager.shared.record(m.ref) == nil, let v = found.first(where: { DownloadManager.shared.record($0.movie.ref) != nil }) { change(to: v) }
        }
        .onDisappear { choosing = false }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { if let what = $0.object as? String, ["choose", "chosen"].contains(what) { choosing = what == "choose" } }
        #endif
    }

    /// "4K, 14 GB"
    private func called(_ v: FilmVersion) -> String { [v.called, Weight.words(model.weight(v.movie))].filter { !$0.isEmpty }.joined(separator: ", ") }

    /// The one that was chosen. What the provider doesn't say about it is taken from the one that was opened.
    private var shown: Movie {
        let first = model.movieInfo[movie.id] ?? movie
        guard let other else { return first }
        var m = model.movieInfo[other.id] ?? other
        m.poster = m.poster.ifBlank(first.poster); m.plot = m.plot.ifBlank(first.plot); m.rating = m.rating.ifBlank(first.rating); m.year = m.year.ifBlank(first.year)
        m.extras = m.extras.or(first.extras)
        return m
    }
    private func change(to v: FilmVersion) {
        other = v.id == movie.id ? nil : v.movie
        model.ensureMovieInfo(v.movie)
    }
    private func item(_ m: Movie) -> PlayItem {
        PlayItem(ref: m.ref, title: Tidy.film(m.name).title, subtitle: [m.year, Tidy.group(m.group).title].filter { !$0.isBlank }.joined(separator: ", "), image: m.poster)
    }

    private func left(_ e: WatchEntry?) -> String {
        guard let e, e.durationMs > 0 else { return "" }
        let min = max(1, (e.durationMs - e.positionMs) / 60_000)
        return min >= 60 ? "\(min / 60) h \(min % 60) min left" : "\(min) min left"
    }
}

/// Others from the same category.
private struct MoreFilms: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.pageMargin) private var margin
    let like: Movie
    @State private var list: [Movie] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !list.isEmpty {
                Heading(text: "More like this").padding(.horizontal, margin)
                PosterRow(count: list.count) { i in
                    DetailLink { FilmScreen(movie: list[i]) } label: { PosterTile(name: list[i].name, image: list[i].poster, year: list[i].year, rating: list[i].rating, width: margin > 20 ? 148 : 112) }
                }
            }
        }
        .task(id: like.id) {
            let all = model.moviesShown.value?.movies ?? [], g = like.group, me = like.ref.id
            list = await Task.detached(priority: .userInitiated) { Array(all.lazy.filter { $0.isIn(g) && $0.ref.id != me }.prefix(16)) }.value
        }
    }
}

/// Posters side by side, from edge to edge.
struct PosterRow<Tile: View>: View {
    @Environment(\.pageMargin) private var margin
    let count: Int
    @ViewBuilder let tile: (Int) -> Tile
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 13) { ForEach(0..<count, id: \.self) { tile($0).inRow() } }
                .padding(.horizontal, margin).padding(.vertical, 2)
        }
    }
}

/// Keeping a film on the phone: start, stop, or throw away.
struct DownloadAction: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    @State private var asking = false
    let item: PlayItem
    /// How big it is, 0 if that isn't known.
    var size: Int64 = 0
    /// There's more than one to choose from.
    var choose: (() -> Void)?
    var body: some View {
        let rec = dl.record(item.ref)
        Group {
            if let p = dl.progress[item.ref.key] {
                ActionButton(icon: "", label: p < 0 ? "Saving" : "\(Int(p * 100))%", progress: p, note: Weight.words(size)) { dl.cancel(item.ref) }.accessibilityHint("Tap to stop")
            } else if rec?.isDone == true {
                ActionButton(icon: "checkmark.circle.fill", label: "Downloaded", note: Weight.words(rec?.bytes ?? 0)) { asking = true }
            } else if rec?.isQueued == true {
                ActionButton(icon: "clock", label: dl.isHeld ? "After this" : "In the queue") { dl.cancel(item.ref) }
            } else if rec?.waitingForNetwork == true {
                ActionButton(icon: "pause.circle", label: "Paused") { model.download(item) }
            } else {
                let failed = rec?.failure.isEmpty == false
                ActionButton(icon: failed ? "exclamationmark.arrow.circlepath" : "arrow.down.to.line", label: failed ? "Try again" : "Download", note: Weight.words(size)) { if !failed, let choose { choose() } else { model.download(item) } }
            }
        }
        .confirmationDialog("Delete this download?", isPresented: $asking, titleVisibility: .visible) {
            Button("Delete download", role: .destructive) { dl.delete(item.ref) }
        } message: { Text("You can still stream it while you're online.") }
    }
}

/// All episodes of a season at once, or of all seasons.
private struct SeasonDownload: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    @State private var asking = false
    let series: Series
    let seasons: [Season]
    let season: Season
    var body: some View {
        let all = season.episodes, had = all.map { dl.record($0.ref) }
        let done = had.filter { $0?.isDone == true }.count, coming = had.filter { $0 != nil && $0?.isDone == false && $0?.failure.isEmpty != false }.count
        let left = zip(all, had).filter { $0.1 == nil || $0.1?.failure.isEmpty == false && $0.1?.isDone == false }.map(\.0)
        Group {
            if left.isEmpty, coming == 0 {
                ActionButton(icon: "checkmark.circle.fill", label: "Downloaded") { model.section = .downloads }
            } else if left.isEmpty {
                ActionButton(icon: "clock", label: "\(done) of \(all.count)") { model.section = .downloads }.accessibilityLabel("\(done) of \(all.count) episodes downloaded")
            } else {
                ActionButton(icon: "arrow.down.to.line", label: "Download") { asking = true }.accessibilityLabel("Download \(season.name)")
            }
        }
        .confirmationDialog("Download \(season.name)?", isPresented: $asking, titleVisibility: .visible) {
            Button((left.count == all.count ? "Download \(left.count) episode\(left.count == 1 ? "" : "s")" : "Download the other \(left.count)") + size(left)) { model.download(series, left) }
            if seasons.count > 1 {
                let had = Set(dl.records.filter { $0.isDone || $0.failure.isEmpty }.map(\.id)), rest = seasons.flatMap(\.episodes).filter { !had.contains($0.ref.key) }
                if rest.count > left.count { Button("All \(seasons.count) seasons, \(rest.count) episodes" + size(rest)) { model.download(series, rest) } }
            }
        } message: { Text(room(left)) }
    }

    private func bytes(_ list: [Episode]) -> Int64 { Weight.together(list.map(model.weight)) }
    private func size(_ list: [Episode]) -> String { let n = Weight.words(bytes(list)); return n.isEmpty ? "" : ", \(n)" }
    private func room(_ list: [Episode]) -> String {
        let free = DownloadManager.room, need = bytes(list), said = Weight.words(free)
        if free > 0, need > free { return "There isn't enough room for all of them: \(said) free." }
        return "They come one after another." + (said.isEmpty ? "" : " \(said) free.")
    }
}

// MARK: a series' page

struct SeriesPage: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL
    let series: Series
    @State private var season: Int?

    var body: some View {
        let x = model.seriesExtras[series.id] ?? MediaExtras()
        let p = Tidy.film(series.name)
        let load = model.seasons[series.id] ?? .loading
        let seasons = load.value ?? []
        TitlePage(backdrop: x.backdrop, poster: series.poster, title: p.title) { middle in
            Facts(rating: series.rating, items: [series.year.ifBlank(p.year).ifBlank(String(x.released.prefix(4))), seasons.isEmpty ? "" : "\(seasons.count) season\(seasons.count == 1 ? "" : "s")"], age: x.ageRating, tags: Array(p.tags.prefix(2)))
            Text(genres(x, or: series.group)).font(.system(size: 14)).foregroundColor(Theme.dim).lineLimit(1).padding(.top, -7)
            VStack(spacing: 10) {
                if let n = next(seasons) {
                    BigButton(icon: "play.fill", title: n.progress > 0 ? "Resume" : "Play", detail: "Season \(n.episode.season), episode \(n.episode.number)", progress: n.progress) { model.playEpisode(series, all: seasons, n.episode) }
                } else if load.isLoading {
                    // Its place, so that nothing moves when the episodes are there.
                    BigButton(icon: "play.fill", title: "Play", detail: "Finding the episodes…") {}.disabled(true).opacity(0.5)
                }
                HStack(alignment: .top, spacing: 4) {
                    let saved = model.isFavourite(series.ref)
                    ActionButton(icon: saved ? "heart.fill" : "heart", label: saved ? "Saved" : "Favourite", on: saved) { model.toggleFavourite(series) }
                    if !seasons.isEmpty { SeasonDownload(series: series, seasons: seasons, season: seasons[open(seasons)]) }
                    if let u = x.trailerUrl { ActionButton(icon: "play.rectangle", label: "Trailer") { openURL(u) } }
                }
            }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity, alignment: middle ? .center : .leading)
            if !series.plot.isBlank { Story(text: series.plot) }
            Credits(extras: x)
        } below: { width in
            switch load {
            case .ready(let list) where list.isEmpty: EmptyScene(art: "tv", title: "No episodes", text: "Your provider hasn't listed any for this series.").frame(height: 380)
            case .ready(let list): episodes(list, width)
            case .failed(let m): EmptyScene(art: "tv", title: "Couldn't load the episodes", text: m, actionTitle: "Try again") { model.ensureSeasons(series, force: true) }.frame(height: 420)
            default: LoadingView(text: "Loading episodes…").frame(height: 300)
            }
        }
        .onAppear { model.ensureSeasons(series) }
    }

    /// The episode to carry on with, or the first.
    private func next(_ seasons: [Season]) -> (episode: Episode, progress: Double)? {
        let all = seasons.flatMap(\.episodes)
        guard let e = model.history.filter({ $0.parentId == series.id }).max(by: { $0.updatedAt < $1.updatedAt }), let i = all.firstIndex(where: { $0.ref.id == e.ref.id }) else { return all.first.map { ($0, 0) } }
        if e.progress > 0.95, i + 1 < all.count { return (all[i + 1], 0) }
        return (all[i], e.progress > 0.95 ? 0 : e.progress)
    }

    /// The season that's open: the one that was chosen, or the one to carry on with.
    private func open(_ list: [Season]) -> Int {
        min(season ?? next(list).flatMap { n in list.firstIndex { $0.episodes.contains { $0.ref.id == n.episode.ref.id } } } ?? 0, list.count - 1)
    }

    private func episodes(_ list: [Season], _ width: CGFloat) -> some View {
        let i = open(list)
        return VStack(alignment: .leading, spacing: 10) {
            SeasonTabs(names: list.map(\.name), chosen: Binding(get: { i }, set: { season = $0 }))
            // The rows are 8 wider than their pictures on each side, for the light behind the one that's playing.
            LazyVStack(spacing: 2) { ForEach(list[i].episodes) { EpisodeLine(series: series, episode: $0, seasons: list, wide: width > 640) } }
                .padding(.horizontal, width > 560 ? 18 : 8)
        }
    }
}

/// Seasons as words, with the red light under the open one.
private struct SeasonTabs: View {
    @Environment(\.pageMargin) private var margin
    let names: [String]
    @Binding var chosen: Int
    @Namespace private var space
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 24) {
                    ForEach(names.indices, id: \.self) { i in
                        let on = i == chosen
                        Button { Knock.chosen(); withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { chosen = i } } label: {
                            Text(names[i]).font(.wide(15.5, on ? .bold : .medium)).foregroundColor(on ? .white : Theme.dim)
                                .frame(minHeight: 44)
                                .overlay(alignment: .bottom) {
                                    if on {
                                        Capsule().fill(Theme.hex(0xFF5A60)).frame(height: 3).shadow(color: Theme.accentBright, radius: 6)
                                            .matchedGeometryEffect(id: "season", in: space)
                                    }
                                }
                        }
                        .buttonStyle(.plain).id(i)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, margin).padding(.bottom, 8)
            }
            .onAppear { proxy.scrollTo(chosen, anchor: .center) }
        }
    }
}

private struct EpisodeLine: View {
    @EnvironmentObject var model: AppModel
    let series: Series
    let episode: Episode
    let seasons: [Season]
    let wide: Bool

    var body: some View {
        let seen = model.history.first { $0.ref.id == episode.ref.id && $0.ref.kind == .episode }?.progress ?? 0
        let name = Tidy.episode(episode.title, of: series.name, number: episode.number)
        let playing = model.player != nil && model.nowPlayingKey == episode.ref.key
        HStack(spacing: 0) {
            Button { Knock.light(); model.playEpisode(series, all: seasons, episode) } label: {
                HStack(alignment: .top, spacing: 13) {
                    let w: CGFloat = wide ? 176 : 118
                    RemoteImage(url: episode.image.ifBlank(series.poster), placeholder: "play.rectangle")
                        .frame(width: w, height: w * 9 / 16)
                        .overlay {
                            Image(systemName: "play.fill").font(.system(size: 13, weight: .bold)).foregroundColor(.white).offset(x: 1)
                                .frame(width: 32, height: 32).background(Circle().fill(.black.opacity(0.5))).overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 0.8))
                        }
                        .overlay(alignment: .bottom) { if seen > 0.01 { Meter(value: seen, lit: true, height: 3).padding(6) } }
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.8))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(episode.number). \(name)").font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                        let facts = [episode.durationSecs > 0 ? "\(max(1, episode.durationSecs / 60)) min" : "", Weight.words(model.weight(episode))].filter { !$0.isEmpty }
                        if !facts.isEmpty { Text(facts.joined(separator: ", ")).font(.system(size: 12.5)).monospacedDigit().foregroundColor(Theme.dim) }
                        if !episode.plot.isBlank { Text(episode.plot).font(.system(size: 13)).foregroundColor(Theme.dim).lineSpacing(1.5).lineLimit(wide ? 3 : 2) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(8).contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            EpisodeDownloadIcon(item: model.episodeItem(series, episode))
        }
        .background { if playing { Chosen(radius: 16) } }
    }
}

extension Tidy {
    /// "Show - S01E02 - The Trip" is "The Trip" on its own series' page.
    static func episode(_ title: String, of series: String, number: Int) -> String {
        var s = title.trimmed
        if let r = s.range(of: #"[Ss]\d{1,2}\s*\.?[Ee]\d{1,4}"#, options: .regularExpression) { s = String(s[r.upperBound...]) }
        else if s.lowercased().hasPrefix(series.lowercased()), s.count > series.count { s = String(s.dropFirst(series.count)) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " -–:.|_"))
        return s.isEmpty || Fmt.fold(s) == Fmt.fold(series) || Int(s) == number ? "Episode \(number)" : s
    }
}
