import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel

    private var continueWatching: [WatchEntry] {
        model.history.filter { $0.ref.kind == .movie || $0.ref.kind == .episode }.filter { $0.progress > 0.01 && $0.progress < 0.95 }
    }
    private var recentChannels: [WatchEntry] { model.history.filter { $0.ref.kind == .live } }

    var body: some View {
        GeometryReader { geo in
            if !Theme.tv && geo.size.width > geo.size.height && geo.size.width > 500 {
                // iPhone on its side, iPad in landscape: everything on one screen, no scrolling.
                landscape(geo.size)
            } else {
                scrolling(wide: Theme.tv || geo.size.width > 600)
            }
        }
    }

    private var banner: some View {
        Image("hero_banner").resizable().aspectRatio(1600 / 290, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
            .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(Theme.stroke, lineWidth: 1))
    }

    private var welcome: some View {
        Panel {
            Text("Welcome to RiggyIPTV").font(Theme.heading).foregroundColor(.white)
            Text("Add the Xtream Codes login or M3U link from your TV provider to get started. You can also send it from your phone.")
                .font(Theme.body).foregroundColor(Theme.muted)
            Button("Add a playlist") { model.section = .playlists }.buttonStyle(PillButtonStyle(primary: true))
        }
    }

    /// Left: banner and the four tiles. Right: the rows, each sized to share the height that's left.
    private func landscape(_ size: CGSize) -> some View {
        let pad: CGFloat = 12
        let gap: CGFloat = 10
        let h = size.height - pad * 2
        // Banner (width / 5.5) plus two rows of tiles (width / 2 * 194 / 420 each) ≈ 0.64 × width.
        let leftW = min(size.width * 0.46, max(200, (h - gap * 2) / 0.64))
        let rows = [!continueWatching.isEmpty, !recentChannels.isEmpty, !model.favourites.isEmpty].filter { $0 }.count
        let rowH = rows > 0 ? (h - CGFloat(rows - 1) * gap) / CGFloat(rows) : h
        // Each row: heading (20) + picture + one caption line (18).
        let picH = max(30, rowH - 46)
        return HStack(alignment: .top, spacing: 16) {
            VStack(spacing: gap) {
                banner
                tiles(columns: 2, spacing: gap)
            }
            .frame(width: leftW)

            VStack(alignment: .leading, spacing: gap) {
                if model.activePlaylist == nil { welcome }
                if !continueWatching.isEmpty {
                    row("Continue watching", compact: true) {
                        ForEach(continueWatching.prefix(20)) { e in
                            EntryCard(entry: e, wide: true, height: picH, compact: true) { model.playEntry(e) }
                        }
                    }
                    .frame(height: rowH, alignment: .top)
                }
                if !recentChannels.isEmpty {
                    row("Recent channels", compact: true) {
                        ForEach(recentChannels.prefix(20)) { e in
                            EntryCard(entry: e, wide: false, height: picH, compact: true) { model.playEntry(e) }
                        }
                    }
                    .frame(height: rowH, alignment: .top)
                }
                if !model.favourites.isEmpty {
                    row("Favourites", compact: true) {
                        ForEach(model.favourites.prefix(20)) { f in FavouriteCard(fav: f, height: picH) }
                    }
                    .frame(height: rowH, alignment: .top)
                }
                if rows == 0 && model.activePlaylist != nil {
                    Text("Channels, movies and episodes you watch will appear here.")
                        .font(Theme.body).foregroundColor(Theme.muted)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(pad)
    }

    private func scrolling(wide: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap * 1.3) {
                banner
                if model.activePlaylist == nil { welcome }
                tiles(columns: wide ? 4 : 2, spacing: Theme.gap)
                if !continueWatching.isEmpty {
                    row("Continue watching") {
                        ForEach(continueWatching.prefix(20)) { e in
                            EntryCard(entry: e, wide: true) { model.playEntry(e) }
                        }
                    }
                }
                if !recentChannels.isEmpty {
                    row("Recent channels") {
                        ForEach(recentChannels.prefix(20)) { e in
                            EntryCard(entry: e, wide: false) { model.playEntry(e) }
                        }
                    }
                }
                if !model.favourites.isEmpty {
                    row("Favourites") {
                        ForEach(model.favourites.prefix(20)) { f in FavouriteCard(fav: f) }
                    }
                }
            }
            .padding(Theme.pad)
            .frame(maxWidth: Theme.tv ? .infinity : 1100)
            .frame(maxWidth: .infinity)
        }
    }

    private func tiles(columns n: Int, spacing: CGFloat) -> some View {
        let items: [(AppSection, String)] = [(.live, "tile_live"), (.movies, "tile_movies"), (.series, "tile_series"), (.guide, "tile_guide")]
        let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: n)
        return LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(items.indices, id: \.self) { i in
                let s = items[i].0
                let image = items[i].1
                Button { model.section = s } label: {
                    Image(image).resizable().aspectRatio(420 / 194, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                        .accessibilityLabel(s.title)
                }
                .buttonStyle(CardButtonStyle())
            }
        }
    }

    private func row<C: View>(_ title: String, compact: Bool = false, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 10) {
            Text(title).font(compact ? Theme.bodyBold : Theme.heading).foregroundColor(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: compact ? 10 : Theme.gap) { content() }
                    .padding(.vertical, Theme.tv ? 24 : compact ? 2 : 4)
                    .padding(.horizontal, Theme.tv ? 12 : 0)
            }
        }
    }
}

struct EntryCard: View {
    let entry: WatchEntry
    let wide: Bool
    /// Picture height; nil = the normal size.
    var height: CGFloat? = nil
    /// One caption line instead of two (landscape home screen).
    var compact = false
    let action: () -> Void

    var body: some View {
        let w: CGFloat = height.map { wide ? $0 * 16 / 9 : $0 / 0.62 } ?? (wide ? (Theme.tv ? 360 : 200) : (Theme.tv ? 220 : 120))
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    RemoteImage(url: entry.image, fit: !wide, placeholder: wide ? "film" : "tv")
                        .frame(width: w, height: wide ? w * 9 / 16 : w * 0.62)
                        .background(Theme.panel2)
                        .clipped()
                    if entry.progress > 0 {
                        GeometryReader { g in
                            Rectangle().fill(Theme.blue).frame(width: g.size.width * entry.progress, height: 5)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
                .frame(width: w, height: wide ? w * 9 / 16 : w * 0.62)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                Text(entry.title).font(Theme.small).foregroundColor(.white).lineLimit(1).frame(width: w, alignment: .leading)
                if !entry.subtitle.isEmpty && !compact {
                    Text(entry.subtitle).font(Theme.tiny).foregroundColor(Theme.dim).lineLimit(1).frame(width: w, alignment: .leading)
                }
            }
        }
        .buttonStyle(CardButtonStyle())
    }
}

struct FavouriteCard: View {
    @EnvironmentObject var model: AppModel
    let fav: Favourite
    /// Picture height; nil = the normal size.
    var height: CGFloat? = nil

    var body: some View {
        let w: CGFloat = height.map { fav.ref.kind == .live ? $0 / 0.62 : $0 / 1.5 } ?? (Theme.tv ? 200 : 110)
        let label = VStack(alignment: .leading, spacing: 6) {
            RemoteImage(url: fav.image, fit: fav.ref.kind == .live, placeholder: fav.ref.kind == .live ? "tv" : "film")
                .frame(width: w, height: fav.ref.kind == .live ? w * 0.62 : w * 1.5)
                .background(Theme.panel2)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
            Text(fav.title).font(Theme.small).foregroundColor(.white).lineLimit(1).frame(width: w, alignment: .leading)
        }
        switch fav.ref.kind {
        case .movie:
            NavigationLink { MovieDetailView(movie: Movie(ref: fav.ref, name: fav.title, group: fav.group, poster: fav.image)) } label: { label }
                .buttonStyle(CardButtonStyle())
        case .series:
            NavigationLink { SeriesDetailView(series: Series(ref: fav.ref, name: fav.title, group: fav.group, poster: fav.image)) } label: { label }
                .buttonStyle(CardButtonStyle())
        default:
            Button { model.playEntry(WatchEntry(ref: fav.ref, title: fav.title, subtitle: fav.group, image: fav.image)) } label: { label }
                .buttonStyle(CardButtonStyle())
        }
    }
}
