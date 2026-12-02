import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel

    private var continueWatching: [WatchEntry] {
        model.history.filter { $0.ref.kind == .movie || $0.ref.kind == .episode }.filter { $0.progress > 0.01 && $0.progress < 0.95 }
    }
    private var recentChannels: [WatchEntry] { model.history.filter { $0.ref.kind == .live } }

    var body: some View {
        GeometryReader { geo in
            // Wide = iPhone on its side, iPad, Apple TV. Keeps the banner short and puts all four tiles in one row.
            let wide = Theme.tv || geo.size.width > 600
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap * 1.3) {
                    Group {
                        if wide && !Theme.tv {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 140)
                                .overlay(Image("hero_banner").resizable().scaledToFill(), alignment: .leading)
                                .clipped()
                        } else {
                            Image("hero_banner").resizable().aspectRatio(1600 / 290, contentMode: .fit)
                        }
                    }
                        .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                        .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(Theme.stroke, lineWidth: 1))

                    if model.activePlaylist == nil {
                        Panel {
                            Text("Welcome to RiggyIPTV").font(Theme.heading).foregroundColor(.white)
                            Text("Add the Xtream Codes login or M3U link from your TV provider to get started. You can also send it from your phone.")
                                .font(Theme.body).foregroundColor(Theme.muted)
                            Button("Add a playlist") { model.section = .playlists }.buttonStyle(PillButtonStyle(primary: true))
                        }
                    }

                    tiles(columns: wide ? 4 : 2)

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
                            ForEach(model.favourites.prefix(20)) { f in
                                FavouriteCard(fav: f)
                            }
                        }
                    }
                }
                .padding(Theme.pad)
                .frame(maxWidth: Theme.tv ? .infinity : 1100)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func tiles(columns n: Int) -> some View {
        let items: [(AppSection, String)] = [(.live, "tile_live"), (.movies, "tile_movies"), (.series, "tile_series"), (.guide, "tile_guide")]
        let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: n)
        return LazyVGrid(columns: columns, spacing: Theme.gap) {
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

    private func row<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Theme.heading).foregroundColor(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Theme.gap) { content() }
                    .padding(.vertical, Theme.tv ? 24 : 4)
                    .padding(.horizontal, Theme.tv ? 12 : 0)
            }
        }
    }
}

struct EntryCard: View {
    let entry: WatchEntry
    let wide: Bool
    let action: () -> Void

    var body: some View {
        let w: CGFloat = wide ? (Theme.tv ? 360 : 200) : (Theme.tv ? 220 : 120)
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
                if !entry.subtitle.isEmpty {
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

    var body: some View {
        let w: CGFloat = Theme.tv ? 200 : 110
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
