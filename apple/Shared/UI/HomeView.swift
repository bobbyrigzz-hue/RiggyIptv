import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel

    private var continueWatching: [WatchEntry] {
        model.visibleHistory.filter { $0.ref.kind == .movie || $0.ref.kind == .episode }.filter { $0.progress > 0.01 && $0.progress < 0.95 }
    }
    private var recentChannels: [WatchEntry] { model.visibleHistory.filter { $0.ref.kind == .live } }

    var body: some View {
        #if os(iOS)
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                landscapeHome(geo.size)
            } else {
                portraitHome(geo.size)
            }
        }
        #else
        scrolling(wide: true)
        #endif
    }

    // MARK: iPhone / iPad: one screen, no scrolling

    private var header: some View {
        banner
            .overlay(alignment: .topTrailing) { VpnPill().scaleEffect(0.85).padding(6) }
            #if os(iOS)
            .overlay(alignment: .bottomLeading) { PlaylistSwitcher().padding(8) }
            #endif
    }

    private func homeTiles(columns: Int, spacing: CGFloat) -> some View {
        let items: [(AppSection, String, String)] = [
            (.live, "Live TV", countText(model.liveShown.value?.channels.count, "channel")),
            (.movies, "Movies", countText(model.moviesShown.value?.movies.count, "movie")),
            (.series, "Series", countText(model.seriesShown.value?.series.count, "series")),
            (.guide, "TV Guide", "What's on now"),
        ]
        let rows = items.count / columns
        return VStack(spacing: spacing) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: spacing) {
                    ForEach(0..<columns, id: \.self) { c in
                        let it = items[r * columns + c]
                        HomeTile(section: it.0, title: it.1, detail: it.2) { model.section = it.0 }
                    }
                }
            }
        }
    }

    private func countText(_ n: Int?, _ noun: String) -> String {
        guard let n, n > 0 else { return "Browse" }
        let plural = noun == "series" ? noun : (n == 1 ? noun : noun + "s")
        return "\(n.formatted()) \(plural)"
    }

    private func portraitHome(_ size: CGSize) -> some View {
        VStack(spacing: 12) {
            header
            if model.activePlaylist == nil { welcome }
            homeTiles(columns: 2, spacing: 12)
            QuickAccess(vertical: false)
                .frame(height: 128)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
    }

    private func landscapeHome(_ size: CGSize) -> some View {
        HStack(spacing: 12) {
            VStack(spacing: 10) {
                header
                homeTiles(columns: 2, spacing: 10)
            }
            .frame(maxWidth: .infinity)
            QuickAccess(vertical: true)
                .frame(width: min(240, size.width * 0.26))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
                if !model.visibleFavourites.isEmpty {
                    row("Favourites") {
                        ForEach(model.visibleFavourites.prefix(20)) { f in FavouriteCard(fav: f) }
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

// MARK: home tiles and quick access

/// A section tile drawn in code, so it looks sharp at any size: gradient, glowing light waves like the
/// Fire TV artwork, a soft gloss, the section icon and a count.
struct HomeTile: View {
    let section: AppSection
    let title: String
    let detail: String
    let action: () -> Void

    private var accent: Color {
        switch section {
        case .live: return Theme.hex(0x6FB2FF)
        case .movies: return Theme.hex(0xFF7A95)
        case .series: return Theme.hex(0xC29BFF)
        case .guide: return Theme.hex(0x5EEAD4)
        default: return Theme.blueBright
        }
    }

    var body: some View {
        Button(action: action) {
            GeometryReader { g in
                let w = g.size.width, h = g.size.height, small = min(w, h)
                ZStack(alignment: .bottomLeading) {
                    Theme.sectionGradient(section)
                    TileWaves(accent: accent)
                    // Large faint icon in the corner.
                    Image(systemName: section.icon)
                        .font(.system(size: small * 0.42, weight: .bold))
                        .foregroundColor(.white.opacity(0.09))
                        .rotationEffect(.degrees(-10))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, h * 0.08).padding(.trailing, w * 0.06)
                    // Gloss across the top.
                    LinearGradient(colors: [Color.white.opacity(0.16), .clear], startPoint: .top, endPoint: .center)
                    VStack(alignment: .leading, spacing: 2) {
                        Image(systemName: section.icon)
                            .font(.system(size: max(18, small * 0.18), weight: .semibold))
                            .foregroundColor(.white)
                            .shadow(color: accent.opacity(0.9), radius: 8)
                            .padding(.bottom, small * 0.06)
                        Text(title).font(.system(size: max(15, small * 0.14), weight: .heavy)).foregroundColor(.white)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        Text(detail).font(.system(size: max(11, small * 0.075), weight: .semibold)).foregroundColor(.white.opacity(0.8))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(max(12, small * 0.1))
                }
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.4), Color.white.opacity(0.05), accent.opacity(0.5)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            }
        }
        .buttonStyle(CardButtonStyle())
        .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
        .accessibilityLabel("\(title), \(detail)")
    }
}

/// Sweeping light streaks along the bottom of a tile, with a soft glow and a bright spark.
struct TileWaves: View {
    let accent: Color
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func wave(_ i: Int) -> Path {
                let k = CGFloat(i)
                let start = CGPoint(x: -w * 0.05, y: h * (0.98 - k * 0.025))
                let end = CGPoint(x: w * 1.05, y: h * (0.50 - k * 0.07))
                var p = Path()
                p.move(to: start)
                p.addCurve(to: end,
                           control1: CGPoint(x: w * 0.40, y: h * (1.02 - k * 0.02)),
                           control2: CGPoint(x: w * 0.62, y: h * (0.50 - k * 0.10)))
                return p
            }
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [accent.opacity(0), accent.opacity(0.9), .white]),
                startPoint: CGPoint(x: 0, y: h), endPoint: CGPoint(x: w, y: h * 0.5))
            // Glow underneath.
            ctx.drawLayer { glow in
                glow.addFilter(.blur(radius: 7))
                for i in 0..<3 { glow.stroke(wave(i), with: shading, lineWidth: 5) }
            }
            // Thin bright lines on top.
            for i in 0..<6 {
                ctx.opacity = 1 - Double(i) * 0.14
                ctx.stroke(wave(i), with: shading, lineWidth: max(0.6, 1.6 - CGFloat(i) * 0.2))
            }
            ctx.opacity = 1
            // Spark where the streaks leave the tile.
            let spark = CGRect(x: w * 0.80, y: h * 0.42, width: w * 0.3, height: w * 0.3)
            ctx.fill(Path(ellipseIn: spark), with: .radialGradient(Gradient(colors: [Color.white.opacity(0.45), accent.opacity(0.15), .clear]),
                                                                    center: CGPoint(x: spark.midX, y: spark.midY), startRadius: 0, endRadius: spark.width / 2))
        }
        .allowsHitTesting(false)
    }
}

/// One small panel for Continue watching, recent channels and favourites, switched with tabs.
struct QuickAccess: View {
    @EnvironmentObject var model: AppModel
    let vertical: Bool
    @State private var tab = 0

    private struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let image: String
        let poster: Bool
        let progress: Double
        let destination: AnyView?
        let action: () -> Void
    }

    private var tabs: [(String, [Item])] {
        let cont = model.visibleHistory
            .filter { ($0.ref.kind == .movie || $0.ref.kind == .episode) && $0.progress > 0.01 && $0.progress < 0.95 }
            .prefix(20).map { e in Item(id: e.id, title: e.title, subtitle: e.subtitle, image: e.image, poster: false, progress: e.progress, destination: nil) { model.playEntry(e) } }
        let chans = model.visibleHistory.filter { $0.ref.kind == .live }
            .prefix(20).map { e in Item(id: e.id, title: e.title, subtitle: e.subtitle, image: e.image, poster: false, progress: 0, destination: nil) { model.playEntry(e) } }
        let favs = model.visibleFavourites.prefix(20).map { f -> Item in
            var dest: AnyView?
            if f.ref.kind == .movie { dest = AnyView(MovieDetailView(movie: Movie(ref: f.ref, name: f.title, group: f.group, poster: f.image))) }
            if f.ref.kind == .series { dest = AnyView(SeriesDetailView(series: Series(ref: f.ref, name: f.title, group: f.group, poster: f.image))) }
            return Item(id: f.id, title: f.title, subtitle: f.group, image: f.image, poster: f.ref.kind != .live, progress: 0, destination: dest) {
                model.playEntry(WatchEntry(ref: f.ref, title: f.title, subtitle: f.group, image: f.image))
            }
        }
        return [("Continue", Array(cont)), ("Channels", Array(chans)), ("Favourites", Array(favs))]
    }

    var body: some View {
        let all = tabs
        let shown = all.indices.filter { !all[$0].1.isEmpty }
        let current = shown.contains(tab) ? tab : (shown.first ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            if shown.isEmpty {
                Text("Your recently watched shows, channels and favourites will appear here.")
                    .font(.system(size: 13)).foregroundColor(Theme.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(shown, id: \.self) { i in
                            Button { withAnimation(.easeOut(duration: 0.2)) { tab = i } } label: {
                                Text(all[i].0).font(.system(size: 12, weight: .bold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .foregroundColor(i == current ? .white : Theme.muted)
                                    .background(Capsule().fill(i == current ? AnyShapeStyle(Theme.selected) : AnyShapeStyle(Theme.panel2)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if vertical {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 6) { ForEach(all[current].1) { it in link(it) { listRow(it) } } }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) { ForEach(all[current].1) { it in link(it) { miniCard(it) } } }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panel.opacity(0.9)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }

    @ViewBuilder
    private func link<L: View>(_ it: Item, @ViewBuilder label: () -> L) -> some View {
        if let d = it.destination {
            NavigationLink { d } label: { label() }.buttonStyle(.plain)
        } else {
            Button(action: it.action) { label() }.buttonStyle(.plain)
        }
    }

    private func thumb(_ it: Item, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: it.image, fit: !it.poster && it.progress == 0, placeholder: it.poster ? "film" : "tv")
                .frame(width: width, height: height)
                .background(Theme.panel2)
            if it.progress > 0 {
                Rectangle().fill(Theme.blueBright).frame(width: width * it.progress, height: 3)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func miniCard(_ it: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            thumb(it, width: 104, height: 58)
            Text(it.title).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1).frame(width: 104, alignment: .leading)
        }
    }

    private func listRow(_ it: Item) -> some View {
        HStack(spacing: 8) {
            thumb(it, width: 58, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(it.title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                if !it.subtitle.isEmpty { Text(it.subtitle).font(.system(size: 10)).foregroundColor(Theme.dim).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
