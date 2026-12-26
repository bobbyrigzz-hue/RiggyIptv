import SwiftUI

extension VodSort {
    func apply<T>(_ items: [T], added: (T) -> Int, rating: (T) -> String, name: (T) -> String) -> [T] {
        switch self {
        case .newest:
            if !items.contains(where: { added($0) > 0 }) { return items }      // the provider doesn't say: keep its order
            return items.enumerated().sorted { (added($0.element), $1.offset) > (added($1.element), $0.offset) }.map(\.element)
        case .rating:
            let r = items.map { Double(rating($0)) ?? 0 }
            return items.indices.sorted { (r[$0], $1) > (r[$1], $0) }.map { items[$0] }
        case .name:
            return items.map { (Fmt.fold(name($0)), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

extension View {
    /// Focus falls away towards the ends of a row, or the top and bottom of a page of posters.
    @ViewBuilder func inRow() -> some View {
        #if os(iOS)
        rowDepth()
        #else
        self
        #endif
    }
    @ViewBuilder func inGrid() -> some View {
        #if os(iOS)
        gridDepth()
        #else
        self
        #endif
    }
    /// The poster on a film's own page turns with the phone.
    @ViewBuilder func heroPoster() -> some View {
        #if os(iOS)
        modifier(Tilting())
        #else
        self
        #endif
    }
}

// Films, series and search on the television. (iPhone and iPad have their own in iOS/UI.)
#if os(tvOS)

struct PosterCard: View {
    let title: String
    let image: String
    var subtitle = ""
    /// Fill the grid column instead of having a fixed width.
    var fluid = false

    var body: some View {
        let w: CGFloat? = fluid ? nil : Theme.posterWidth
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay(RemoteImage(url: image, placeholder: "film", title: title))
                .background(Theme.panel2)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                .frame(width: w)
            Text(title).font(Theme.small.weight(.medium)).foregroundColor(.white).lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: w ?? .infinity, alignment: .leading)
            if !subtitle.isEmpty {
                Text(subtitle).font(Theme.tiny).foregroundColor(Theme.dim).lineLimit(1).frame(maxWidth: w ?? .infinity, alignment: .leading)
            }
        }
        .frame(width: w)
        .contentShape(Rectangle())
    }
}

/// A poster as a link to its page.
struct PosterLink<D: View, L: View>: View {
    @ViewBuilder let destination: () -> D
    @ViewBuilder let label: () -> L
    var body: some View {
        #if os(iOS)
        DetailLink(destination: destination, label: label)
        #else
        NavigationLink { destination() } label: { label() }.buttonStyle(CardButtonStyle())
        #endif
    }
}

/// Remembers a sorted list, so scrolling a big catalogue doesn't sort it again and again.
final class SortMemo<T> {
    private var key = ""
    private var value: [T] = []
    func get(_ k: String, _ make: () -> [T]) -> [T] {
        if k != key { value = make(); key = k }
        return value
    }
}

private var posterColumns: [GridItem] {
    #if os(tvOS)
    [GridItem(.adaptive(minimum: Theme.posterWidth, maximum: Theme.posterWidth + 20), spacing: Theme.gap, alignment: .top)]
    #else
    [GridItem(.adaptive(minimum: 92, maximum: 170), spacing: Theme.gap, alignment: .top)]
    #endif
}

struct MoviesView: View {
    @EnvironmentObject var model: AppModel
    private var group: String { model.lastGroup[.movies] ?? AppModel.all }
    @State private var memo = SortMemo<Movie>()

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.moviesShown, loadingText: "Loading movies…", retry: { model.ensureMovies(force: true) }) { lib in
                let items = memo.get("\(group)|\(model.vodSort.rawValue)|\(lib.movies.count)|\(lib.movies.first?.id ?? "")|\(lib.movies.last?.id ?? "")") {
                    model.vodSort.apply(group == AppModel.all ? lib.movies : lib.movies.filter { $0.group == group }, added: \.added, rating: \.rating, name: \.name)
                }
                GroupedLayout(groups: lib.groups, selected: model.groupBinding(.movies), section: .movies) {
                    if items.isEmpty {
                        MessageView(icon: "film", title: "No movies here", text: "Your provider doesn't list any movies in this playlist.")
                    } else {
                        ScrollView {
                            LazyVGrid(columns: posterColumns, spacing: Theme.gap * 1.4) {
                                ForEach(items) { m in
                                    PosterLink { MovieDetailView(movie: m) } label: {
                                        PosterCard(title: m.name, image: m.poster, subtitle: m.year, fluid: !Theme.tv)
                                    }
                                    .inGrid()
                                }
                            }
                            .padding(Theme.tv ? 30 : 12)
                        }
                    }
                }
            }
            .onAppear { model.ensureMovies() }
        }
    }
}

struct MovieDetailView: View {
    @EnvironmentObject var model: AppModel
    let movie: Movie

    var body: some View {
        let m = model.movieInfo[movie.id] ?? movie
        let entry = model.history.first { $0.ref.key == movie.ref.key }
        let resume = model.resumePosition(PlayItem(ref: m.ref, title: m.name))
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            hero(m.extras.backdrop, poster: m.poster)
            detailLayout(poster: m.poster) {
                Text(m.name).font(Theme.hero).foregroundColor(.white).lineLimit(4).minimumScaleFactor(0.7)
                FactBadges(year: m.year, rating: m.rating, extras: m.extras, group: m.group)
            } content: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.gap) { movieButtons(m, resume: resume) }
                    VStack(alignment: .leading, spacing: 10) { movieButtons(m, resume: resume) }
                }
                #if os(iOS)
                DownloadButton(item: PlayItem(ref: m.ref, title: m.name, subtitle: [m.year, m.group].filter { !$0.isBlank }.joined(separator: "  ·  "), image: m.poster))
                #endif
                if let e = entry, e.progress > 0 {
                    ProgressView(value: e.progress).tint(Theme.accent).frame(maxWidth: 400)
                }
                Text(m.plot.ifBlank("No description from your provider.")).font(Theme.body).foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                CreditsBlock(extras: m.extras)
            }
            .padding(.top, Theme.tv ? -70 : -150)
            MoreLikeThis(items: similar(m))
          }
        }
        .coordinateSpace(name: "page")
        .ignoresSafeArea(edges: .top)
        .onAppear { model.ensureMovieInfo(movie) }
    }

    private func similar(_ m: Movie) -> [(String, String, String, AnyView)] {
        let all = model.moviesShown.value?.movies ?? []
        return Array(all.filter { $0.group == m.group && $0.id != m.id }.prefix(14))
            .map { ($0.id, $0.name, $0.poster, AnyView(MovieDetailView(movie: $0))) }
    }

    @ViewBuilder private func movieButtons(_ m: Movie, resume: Int) -> some View {
                HStack(spacing: Theme.gap) {
                    if resume > 0 {
                        Button("Resume from \(Fmt.duration(resume))") { model.playMovie(m) }.buttonStyle(PillButtonStyle(primary: true))
                        Button("Start over") { model.open([PlayItem(ref: m.ref, title: m.name, subtitle: m.group, image: m.poster)], index: 0, startAt: 0) }
                            .buttonStyle(PillButtonStyle())
                    } else {
                        Button("Play") { model.playMovie(m) }.buttonStyle(PillButtonStyle(primary: true))
                    }
                }
                HStack(spacing: Theme.gap) {
                    TrailerButton(extras: m.extras)
                    Button { model.toggleFavourite(m) } label: {
                        Label(model.isFavourite(m.ref) ? "Saved" : "Favourite", systemImage: model.isFavourite(m.ref) ? "heart.fill" : "heart")
                    }
                    .buttonStyle(PillButtonStyle())
                }
    }
}

@ViewBuilder private func hero(_ backdrop: String, poster: String) -> some View {
    #if os(iOS)
    FilmHero(image: backdrop, poster: poster)
    #else
    BackdropHero(image: backdrop.ifBlank(poster), blurred: backdrop.isBlank)
    #endif
}

#if os(tvOS)
/// Wide artwork across the top of a detail page, fading into the background.
struct BackdropHero: View {
    let image: String
    var blurred = false
    private let low = false
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Theme.tv ? 420 : low ? 165 : 260)
            .overlay(RemoteImage(url: image, placeholder: "film").blur(radius: blurred ? 18 : 0))
            .clipped()
            .overlay(LinearGradient(colors: [Color.black.opacity(0.35), .clear, Theme.bg.opacity(0.85), Theme.bg],
                                    startPoint: .top, endPoint: .bottom))
            .mask {
                // Sideways the picture stops short of the screen's edges, so it fades out instead.
                LinearGradient(stops: [.init(color: .black.opacity(low ? 0 : 1), location: 0), .init(color: .black, location: 0.12),
                                       .init(color: .black, location: 0.88), .init(color: .black.opacity(low ? 0 : 1), location: 1)], startPoint: .leading, endPoint: .trailing)
            }
            .allowsHitTesting(false)
    }
}

#endif

/// Year, rating, runtime, age rating and genres as small badges.
struct FactBadges: View {
    let year: String
    let rating: String
    let extras: MediaExtras
    var group: String = ""
    var body: some View {
        let genres = extras.genre.split(whereSeparator: { $0 == "," || $0 == "/" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(3)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !rating.isBlank { Badge(text: "★ \(rating)", color: Theme.amber) }
                if !year.isBlank { Badge(text: year, color: Theme.panel2) }
                if !extras.runtime.isBlank { Badge(text: extras.runtime, color: Theme.panel2) }
                if !extras.ageRating.isBlank { Badge(text: extras.ageRating, color: Theme.accent.opacity(0.8)) }
                ForEach(Array(genres), id: \.self) { g in Badge(text: g, color: Theme.ember.opacity(0.75)) }
                if genres.isEmpty && !group.isBlank { Badge(text: group, color: Theme.panel2) }
            }
        }
    }
}

/// Director, cast, country and release date, when the provider sent them.
struct CreditsBlock: View {
    let extras: MediaExtras
    var body: some View {
        let rows = [("Director", extras.director), ("Cast", extras.cast), ("Country", extras.country), ("Released", extras.released)]
            .filter { !$0.1.isBlank }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows, id: \.0) { r in
                    HStack(alignment: .top, spacing: 10) {
                        Text(r.0).font(Theme.small.weight(.semibold)).foregroundColor(Theme.dim).frame(width: Theme.tv ? 160 : 72, alignment: .leading)
                        Text(r.1).font(Theme.small).foregroundColor(Theme.muted).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: 700, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.corner).fill(Theme.panel.opacity(0.8)))
        }
    }
}

/// Opens the trailer on YouTube (iPhone and iPad).
struct TrailerButton: View {
    let extras: MediaExtras
    var body: some View {
        #if os(iOS)
        if let url = extras.trailerUrl {
            Link(destination: url) { Label("Trailer", systemImage: "play.rectangle.fill") }
                .buttonStyle(PillButtonStyle())
        }
        #endif
    }
}

/// A row of posters from the same category.
struct MoreLikeThis: View {
    let items: [(String, String, String, AnyView)]
    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("More like this").font(Theme.heading).foregroundColor(.white).padding(.horizontal, Theme.pad)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Theme.gap) {
                        ForEach(items.indices, id: \.self) { i in
                            PosterLink { items[i].3 } label: { PosterCard(title: items[i].1, image: items[i].2) }
                                .inRow()
                        }
                    }
                    .padding(.horizontal, Theme.pad).padding(.vertical, Theme.tv ? 24 : 4)
                }
            }
            .padding(.bottom, Theme.pad)
        }
    }
}

/// Poster beside details on Apple TV and iPad; stacked on narrow iPhone screens.
@ViewBuilder
func detailLayout<C: View, H: View>(poster: String, @ViewBuilder heading: () -> H, @ViewBuilder content: () -> C) -> some View {
    let w: CGFloat = Theme.tv ? 380 : 160
    ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: Theme.pad) {
            RemoteImage(url: poster, placeholder: "film").frame(width: w, height: w * 1.5).clipShape(RoundedRectangle(cornerRadius: Theme.corner)).heroPoster()
            VStack(alignment: .leading, spacing: Theme.gap) { heading(); content() }.frame(minWidth: 380, alignment: .leading)
        }
        VStack(alignment: .leading, spacing: Theme.gap) {
            // On a phone the title sits beside the poster, so the buttons are on the first screen.
            HStack(alignment: .bottom, spacing: 14) {
                RemoteImage(url: poster, placeholder: "film").frame(width: 122, height: 183).clipShape(RoundedRectangle(cornerRadius: Theme.corner)).heroPoster()
                VStack(alignment: .leading, spacing: 10) { heading() }
            }
            content()
        }
    }
    .padding(Theme.pad)
    .frame(maxWidth: .infinity, alignment: .leading)
}

struct SeriesListView: View {
    @EnvironmentObject var model: AppModel
    private var group: String { model.lastGroup[.series] ?? AppModel.all }
    @State private var memo = SortMemo<Series>()

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.seriesShown, loadingText: "Loading series…", retry: { model.ensureSeries(force: true) }) { lib in
                let items = memo.get("\(group)|\(model.vodSort.rawValue)|\(lib.series.count)|\(lib.series.first?.id ?? "")|\(lib.series.last?.id ?? "")") {
                    model.vodSort.apply(group == AppModel.all ? lib.series : lib.series.filter { $0.group == group }, added: \.added, rating: \.rating, name: \.name)
                }
                GroupedLayout(groups: lib.groups, selected: model.groupBinding(.series), section: .series) {
                    if items.isEmpty {
                        MessageView(icon: "play.rectangle.on.rectangle", title: "No series here", text: "Your provider doesn't list any series in this playlist.")
                    } else {
                        ScrollView {
                            LazyVGrid(columns: posterColumns, spacing: Theme.gap * 1.4) {
                                ForEach(items) { s in
                                    PosterLink { SeriesDetailView(series: s) } label: {
                                        PosterCard(title: s.name, image: s.poster, subtitle: s.year, fluid: !Theme.tv)
                                    }
                                    .inGrid()
                                }
                            }
                            .padding(Theme.tv ? 30 : 12)
                        }
                    }
                }
            }
            .onAppear { model.ensureSeries() }
        }
    }
}

struct SeriesDetailView: View {
    @EnvironmentObject var model: AppModel
    let series: Series
    @State private var seasonIndex = 0
    init(series: Series) { self.series = series }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                let extras = model.seriesExtras[series.id] ?? MediaExtras()
                hero(extras.backdrop, poster: series.poster)
                detailLayout(poster: series.poster) {
                    Text(series.name).font(Theme.hero).foregroundColor(.white).lineLimit(4).minimumScaleFactor(0.7)
                    FactBadges(year: series.year, rating: series.rating, extras: extras, group: series.group)
                } content: {
                    if !series.plot.isEmpty {
                        Text(series.plot).font(Theme.body).foregroundColor(Theme.muted).lineLimit(6)
                    }
                    HStack(spacing: Theme.gap) {
                        TrailerButton(extras: extras)
                        Button { model.toggleFavourite(series) } label: {
                            Label(model.isFavourite(series.ref) ? "Saved" : "Favourite", systemImage: model.isFavourite(series.ref) ? "heart.fill" : "heart")
                        }
                        .buttonStyle(PillButtonStyle())
                    }
                    CreditsBlock(extras: extras)
                }
                .padding(.top, Theme.tv ? -70 : -150)
                LoadSwitch(load: model.seasons[series.id] ?? .loading, loadingText: "Loading episodes…", retry: { model.ensureSeasons(series, force: true) }) { seasons in
                    if seasons.isEmpty {
                        MessageView(icon: "play.rectangle", title: "No episodes", text: "Your provider didn't list any episodes for this series.")
                    } else {
                        let idx = min(seasonIndex, seasons.count - 1)
                        VStack(alignment: .leading, spacing: Theme.gap) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(seasons.indices, id: \.self) { i in
                                        Button(seasons[i].name) { seasonIndex = i }.buttonStyle(PillButtonStyle(primary: i == idx))
                                    }
                                }
                                .padding(.vertical, Theme.tv ? 16 : 4).padding(.horizontal, 4)
                            }
                            LazyVStack(spacing: Theme.tv ? 8 : 4) {
                                ForEach(seasons[idx].episodes) { ep in episodeRow(ep, seasons: seasons) }
                            }
                        }
                        .padding(.horizontal, Theme.pad)
                    }
                }
                .frame(minHeight: 200)
            }
        }
        .coordinateSpace(name: "page")
        .ignoresSafeArea(edges: .top)
        .onAppear { model.ensureSeasons(series) }
    }

    @ViewBuilder
    private func episodeRow(_ ep: Episode, seasons: [Season]) -> some View {
        #if os(iOS)
        HStack(spacing: 4) {
            episodeButton(ep, seasons: seasons)
            EpisodeDownloadIcon(item: PlayItem(ref: ep.ref, title: ep.title, subtitle: "\(series.name)  ·  S\(ep.season) E\(ep.number)",
                                               image: ep.image.ifBlank(series.poster), parentId: series.id))
        }
        #else
        episodeButton(ep, seasons: seasons)
        #endif
    }

    private func episodeButton(_ ep: Episode, seasons: [Season]) -> some View {
        let entry = model.history.first { $0.ref.key == ep.ref.key }
        return Button { model.playEpisode(series, all: seasons, ep) } label: {
            HStack(alignment: .top, spacing: Theme.gap) {
                RemoteImage(url: ep.image.ifBlank(series.poster), placeholder: "play.rectangle")
                    .frame(width: Theme.tv ? 220 : 110, height: Theme.tv ? 124 : 62)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(ep.number). \(ep.title)").font(Theme.bodyBold).lineLimit(1)
                    if ep.durationSecs > 0 {
                        Text("\(ep.durationSecs / 60) min").font(Theme.small).foregroundColor(Theme.dim)
                    }
                    if !ep.plot.isEmpty { Text(ep.plot).font(Theme.small).foregroundColor(Theme.dim).lineLimit(2) }
                    if let e = entry, e.progress > 0 {
                        ProgressView(value: e.progress).tint(Theme.accent).frame(maxWidth: 300)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(RowButtonStyle())
    }
}

// MARK: search, favourites, history

struct SearchView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""

    var body: some View {
        let r = model.search(query)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                TextField("Search channels, movies and series", text: $query)
                    .font(Theme.body)
                    .textFieldStyle(.plain)
                    .padding(Theme.tv ? 18 : 12)
                    .background(RoundedRectangle(cornerRadius: Theme.corner).fill(Theme.panel2))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    #endif
                if model.activePlaylist == nil {
                    NoPlaylistView()
                } else if query.isBlank {
                    Text("Type a name to search the current playlist.").font(Theme.body).foregroundColor(Theme.muted)
                } else if r.isEmpty {
                    Text("Nothing found for “\(query)”.").font(Theme.body).foregroundColor(Theme.muted)
                    if model.movies.isLoading || model.series.isLoading {
                        Text("Movies and series are still loading…").font(Theme.small).foregroundColor(Theme.dim)
                    }
                } else {
                    if !r.channels.isEmpty {
                        Text("Channels").font(Theme.heading).foregroundColor(.white)
                        LazyVStack(spacing: Theme.tv ? 8 : 4) {
                            ForEach(r.channels) { c in ChannelRow(channel: c, context: r.channels) }
                        }
                    }
                    if !r.movies.isEmpty { posterRow("Movies", r.movies.map { ($0.id, $0.name, $0.poster, AnyView(MovieDetailView(movie: $0))) }) }
                    if !r.series.isEmpty { posterRow("Series", r.series.map { ($0.id, $0.name, $0.poster, AnyView(SeriesDetailView(series: $0))) }) }
                }
            }
            .padding(Theme.pad)
        }
        .onAppear {
            model.ensureMovies()
            model.ensureSeries()
        }
        #if DEBUG && os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: .demoTyping)) { query = $0.object as? String ?? "" }
        #endif
    }

    private func posterRow(_ title: String, _ items: [(String, String, String, AnyView)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.heading).foregroundColor(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Theme.gap) {
                    ForEach(items.indices, id: \.self) { i in
                        PosterLink { items[i].3 } label: { PosterCard(title: items[i].1, image: items[i].2) }
                            .inRow()
                    }
                }
                .padding(.vertical, Theme.tv ? 24 : 4).padding(.horizontal, Theme.tv ? 12 : 0)
            }
        }
    }
}

struct FavouritesView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if model.visibleFavourites.isEmpty {
            MessageView(icon: "heart", title: "No favourites yet", text: "Use the heart button on channels, movies and series to keep them here.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    HStack {
                        #if os(tvOS)
                        ScreenTitle(title: "Favourites", subtitle: "\(model.visibleFavourites.count) saved")
                        #else
                        Text("\(model.visibleFavourites.count) saved").font(Theme.small).foregroundColor(Theme.dim).frame(maxWidth: .infinity, alignment: .leading)
                        #endif
                        Button("Clear all") { model.clearFavourites() }.buttonStyle(PillButtonStyle())
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.tv ? 200 : 110), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
                        ForEach(model.visibleFavourites) { f in FavouriteCard(fav: f) }
                    }
                    .padding(.vertical, Theme.tv ? 20 : 0)
                }
                .padding(Theme.pad)
            }
        }
    }
}

struct RecentView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if model.visibleHistory.isEmpty {
            MessageView(icon: "clock", title: "Nothing watched yet", text: "Channels, movies and episodes you watch appear here.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    HStack {
                        #if os(tvOS)
                        ScreenTitle(title: "Recently watched")
                        #else
                        Spacer(minLength: 0)
                        #endif
                        Button("Clear history") { model.clearHistory() }.buttonStyle(PillButtonStyle())
                    }
                    LazyVStack(spacing: Theme.tv ? 8 : 4) {
                        ForEach(model.visibleHistory) { e in
                            Button { model.playEntry(e) } label: {
                                HStack(spacing: Theme.gap) {
                                    ChannelLogo(url: e.image)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(e.title).font(Theme.bodyBold).lineLimit(1)
                                        Text([e.subtitle, Fmt.dayTime(e.updatedAt, use24h: model.settings.use24h)].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                                            .font(Theme.small).foregroundColor(Theme.dim).lineLimit(1)
                                        if e.progress > 0 && e.progress < 0.97 {
                                            ProgressView(value: e.progress).tint(Theme.accent).frame(maxWidth: 260)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                            .buttonStyle(RowButtonStyle())
                        }
                    }
                }
                .padding(Theme.pad)
            }
        }
    }
}
#endif
