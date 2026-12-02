import SwiftUI

struct PosterCard: View {
    let title: String
    let image: String
    var subtitle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RemoteImage(url: image, placeholder: "film")
                .frame(width: Theme.posterWidth, height: Theme.posterWidth * 1.5)
                .background(Theme.panel2)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
            Text(title).font(Theme.small).foregroundColor(.white).lineLimit(2, reservesSpace: true)
                .frame(width: Theme.posterWidth, alignment: .leading)
            if !subtitle.isEmpty {
                Text(subtitle).font(Theme.tiny).foregroundColor(Theme.dim).lineLimit(1).frame(width: Theme.posterWidth, alignment: .leading)
            }
        }
    }
}

private var posterColumns: [GridItem] {
    [GridItem(.adaptive(minimum: Theme.posterWidth, maximum: Theme.posterWidth + 20), spacing: Theme.gap, alignment: .top)]
}

struct MoviesView: View {
    @EnvironmentObject var model: AppModel
    @State private var group = AppModel.all

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.movies, loadingText: "Loading movies…", retry: { model.ensureMovies(force: true) }) { lib in
                let items = group == AppModel.all ? lib.movies : lib.movies.filter { $0.group == group }
                GroupedLayout(groups: lib.groups, selected: $group) {
                    if items.isEmpty {
                        MessageView(icon: "film", title: "No movies here", text: "Your provider doesn't list any movies in this playlist.")
                    } else {
                        ScrollView {
                            LazyVGrid(columns: posterColumns, spacing: Theme.gap * 1.4) {
                                ForEach(items) { m in
                                    NavigationLink { MovieDetailView(movie: m) } label: {
                                        PosterCard(title: m.name, image: m.poster, subtitle: m.year)
                                    }
                                    .buttonStyle(CardButtonStyle())
                                }
                            }
                            .padding(Theme.tv ? 30 : Theme.pad)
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
            detailLayout(poster: m.poster) {
                Text(m.name).font(Theme.hero).foregroundColor(.white)
                HStack(spacing: 12) {
                    if !m.year.isEmpty { Badge(text: m.year, color: Theme.panel2) }
                    if !m.rating.isEmpty { Badge(text: "★ \(m.rating)", color: Theme.amber) }
                    Badge(text: m.group, color: Theme.panel2)
                }
                Text(m.plot.ifBlank("No description from your provider.")).font(Theme.body).foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.gap) {
                    if resume > 0 {
                        Button("Resume from \(Fmt.duration(resume))") { model.playMovie(m) }.buttonStyle(PillButtonStyle(primary: true))
                        Button("Start over") { model.open([PlayItem(ref: m.ref, title: m.name, subtitle: m.group, image: m.poster)], index: 0, startAt: 0) }
                            .buttonStyle(PillButtonStyle())
                    } else {
                        Button("Play") { model.playMovie(m) }.buttonStyle(PillButtonStyle(primary: true))
                    }
                    Button(model.isFavourite(m.ref) ? "Remove favourite" : "Add to favourites") { model.toggleFavourite(m) }
                        .buttonStyle(PillButtonStyle())
                }
                #if os(iOS)
                DownloadButton(item: PlayItem(ref: m.ref, title: m.name, subtitle: [m.year, m.group].filter { !$0.isBlank }.joined(separator: "  ·  "), image: m.poster))
                #endif
                if let e = entry, e.progress > 0 {
                    ProgressView(value: e.progress).tint(Theme.blue).frame(maxWidth: 400)
                }
            }
        }
        .onAppear { model.ensureMovieInfo(movie) }
    }
}

/// Poster beside details on Apple TV and iPad; stacked on narrow iPhone screens.
@ViewBuilder
func detailLayout<C: View>(poster: String, @ViewBuilder content: () -> C) -> some View {
    let w: CGFloat = Theme.tv ? 380 : 160
    ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: Theme.pad) {
            RemoteImage(url: poster, placeholder: "film").frame(width: w, height: w * 1.5).clipShape(RoundedRectangle(cornerRadius: Theme.corner))
            VStack(alignment: .leading, spacing: Theme.gap) { content() }.frame(minWidth: 300, alignment: .leading)
        }
        VStack(alignment: .leading, spacing: Theme.gap) {
            RemoteImage(url: poster, placeholder: "film").frame(width: w, height: w * 1.5).clipShape(RoundedRectangle(cornerRadius: Theme.corner))
            content()
        }
    }
    .padding(Theme.pad)
    .frame(maxWidth: .infinity, alignment: .leading)
}

struct SeriesListView: View {
    @EnvironmentObject var model: AppModel
    @State private var group = AppModel.all

    var body: some View {
        if model.activePlaylist == nil {
            NoPlaylistView()
        } else {
            LoadSwitch(load: model.series, loadingText: "Loading series…", retry: { model.ensureSeries(force: true) }) { lib in
                let items = group == AppModel.all ? lib.series : lib.series.filter { $0.group == group }
                GroupedLayout(groups: lib.groups, selected: $group) {
                    if items.isEmpty {
                        MessageView(icon: "play.rectangle.on.rectangle", title: "No series here", text: "Your provider doesn't list any series in this playlist.")
                    } else {
                        ScrollView {
                            LazyVGrid(columns: posterColumns, spacing: Theme.gap * 1.4) {
                                ForEach(items) { s in
                                    NavigationLink { SeriesDetailView(series: s) } label: {
                                        PosterCard(title: s.name, image: s.poster, subtitle: s.year)
                                    }
                                    .buttonStyle(CardButtonStyle())
                                }
                            }
                            .padding(Theme.tv ? 30 : Theme.pad)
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
                detailLayout(poster: series.poster) {
                    Text(series.name).font(Theme.hero).foregroundColor(.white)
                    HStack(spacing: 12) {
                        if !series.year.isEmpty { Badge(text: series.year, color: Theme.panel2) }
                        if !series.rating.isEmpty { Badge(text: "★ \(series.rating)", color: Theme.amber) }
                    }
                    if !series.plot.isEmpty {
                        Text(series.plot).font(Theme.body).foregroundColor(Theme.muted).lineLimit(6)
                    }
                    Button(model.isFavourite(series.ref) ? "Remove favourite" : "Add to favourites") { model.toggleFavourite(series) }
                        .buttonStyle(PillButtonStyle())
                }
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
                        ProgressView(value: e.progress).tint(Theme.blue).frame(maxWidth: 300)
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
    }

    private func posterRow(_ title: String, _ items: [(String, String, String, AnyView)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.heading).foregroundColor(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Theme.gap) {
                    ForEach(items.indices, id: \.self) { i in
                        NavigationLink { items[i].3 } label: { PosterCard(title: items[i].1, image: items[i].2) }
                            .buttonStyle(CardButtonStyle())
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
        if model.favourites.isEmpty {
            MessageView(icon: "heart", title: "No favourites yet", text: "Use the heart button on channels, movies and series to keep them here.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    HStack {
                        ScreenTitle(title: "Favourites", subtitle: "\(model.favourites.count) saved")
                        Button("Clear all") { model.clearFavourites() }.buttonStyle(PillButtonStyle())
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.tv ? 200 : 110), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
                        ForEach(model.favourites) { f in FavouriteCard(fav: f) }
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
        if model.history.isEmpty {
            MessageView(icon: "clock", title: "Nothing watched yet", text: "Channels, movies and episodes you watch appear here.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    HStack {
                        ScreenTitle(title: "Recently watched")
                        Button("Clear history") { model.clearHistory() }.buttonStyle(PillButtonStyle())
                    }
                    LazyVStack(spacing: Theme.tv ? 8 : 4) {
                        ForEach(model.history) { e in
                            Button { model.playEntry(e) } label: {
                                HStack(spacing: Theme.gap) {
                                    ChannelLogo(url: e.image)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(e.title).font(Theme.bodyBold).lineLimit(1)
                                        Text([e.subtitle, Fmt.dayTime(e.updatedAt, use24h: model.settings.use24h)].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                                            .font(Theme.small).foregroundColor(Theme.dim).lineLimit(1)
                                        if e.progress > 0 && e.progress < 0.97 {
                                            ProgressView(value: e.progress).tint(Theme.blue).frame(maxWidth: 260)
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
