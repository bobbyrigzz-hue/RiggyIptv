import SwiftUI

/// Home: carry on with one tap, then every part of the app, then rows of things you watch.
struct HomeView: View {
    @EnvironmentObject var model: AppModel

    private var continueWatching: [WatchEntry] {
        model.visibleHistory.filter { $0.ref.kind == .movie || $0.ref.kind == .episode || $0.ref.kind == .catchup }.filter { $0.progress > 0.01 && $0.progress < 0.95 }
    }
    private var recentChannels: [WatchEntry] { model.visibleHistory.filter { $0.ref.kind == .live } }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 620
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.tv ? 36 : 22) {
                    #if os(tvOS)
                    if model.activePlaylist == nil { welcome } else { spotlight; tiles(columns: 3) }
                    #else
                    if model.activePlaylist == nil {
                        welcome
                    } else {
                        // The three big cards and what you were watching fill the first screen.
                        VStack(spacing: 12) {
                            if wide {
                                let h = min(420, max(150, geo.size.height - 66 - 12 - 14))
                                HStack(spacing: 12) { ForEach(Self.big) { card($0, tall: true).frame(height: h) } }
                            } else {
                                let h = min(230, max(118, (geo.size.height - 66 - 36 - 14) / 3))
                                ForEach(Self.big) { card($0, tall: false).frame(height: h) }
                            }
                            resumeBar
                        }
                        channelGrid
                    }
                    #endif
                    rows
                }
                .padding(.horizontal, Theme.pad)
                .padding(.top, Theme.tv ? 24 : 4)
                .padding(.bottom, 28)
            }
        }
    }

    // MARK: your channels

    #if os(iOS)
    private static let big: [AppSection] = [.live, .movies, .series]

    private func card(_ s: AppSection, tall: Bool) -> some View {
        PictureCard(title: s.title, detail: detail(s), picture: "card-\(s.rawValue)-\(tall ? "tall" : "wide")") { model.section = s }
    }

    @ViewBuilder private var resumeBar: some View {
        if let e = spotlightEntry {
            ResumeBar(entry: e) { model.playEntry(e) }
        } else if case .failed(let m) = model.live {
            HStack(spacing: 12) {
                Text(m).font(Theme.small).foregroundColor(Theme.muted).lineLimit(3)
                Spacer(minLength: 0)
                Button("Try again", action: model.retryLive).buttonStyle(PillButtonStyle(primary: true))
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
        }
    }

    /// The channels watched most recently, with what's on now. Before any, the first few of the playlist.
    private var myChannels: [WatchEntry] {
        let seen = Array(recentChannels.prefix(6))
        if seen.count == 6 { return seen }
        let more = (model.liveShown.value?.channels.prefix(12) ?? []).filter { c in !seen.contains { $0.ref.key == c.ref.key } }
            .map { WatchEntry(ref: $0.ref, title: $0.name, subtitle: $0.group, image: $0.logo) }
        return Array((seen + more).prefix(6))
    }

    @ViewBuilder private var channelGrid: some View {
        if !myChannels.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your channels").font(Theme.heading).foregroundColor(.white)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    ForEach(myChannels) { e in ChannelNowCard(entry: e, fluid: true) { model.playEntry(e) } }
                }
            }
        }
    }
    #endif

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your TV, films and series in one place").font(Theme.hero).foregroundColor(.white).fixedSize(horizontal: false, vertical: true)
            Text("Add the login or M3U link from your TV provider and everything appears here.")
                .font(Theme.body).foregroundColor(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            Button("Add a playlist") { model.section = .playlists }.buttonStyle(PillButtonStyle(light: true))
        }
        .padding(Theme.tv ? 40 : 22)
        .frame(maxWidth: .infinity, minHeight: Theme.tv ? 0 : 230, alignment: .bottomLeading)
        #if os(iOS)
        .background {
            Image("card-live-wide").resizable().scaledToFill()
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
        }
        #else
        .background(SpeedBackdrop())
        #endif
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: the big card

    /// What to carry on with: whichever was watched last, or the first favourite, or the first channel.
    private var spotlightEntry: WatchEntry? {
        if let e = [continueWatching.first, recentChannels.first].compactMap({ $0 }).max(by: { $0.updatedAt < $1.updatedAt }) { return e }
        if let f = model.visibleFavourites.first(where: { $0.ref.kind == .live }) { return WatchEntry(ref: f.ref, title: f.title, subtitle: f.group, image: f.image) }
        return model.liveShown.value?.channels.first.map { WatchEntry(ref: $0.ref, title: $0.name, subtitle: $0.group, image: $0.logo) }
    }

    @ViewBuilder private var spotlight: some View {
        if let e = spotlightEntry {
            SpotlightCard(entry: e) { model.playEntry(e) }
        } else {
            HStack(spacing: 14) {
                if case .failed(let m) = model.live {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Couldn't load your playlist").font(Theme.heading).foregroundColor(.white)
                        Text(m).font(Theme.small).foregroundColor(.white.opacity(0.85)).lineLimit(3)
                        Button("Try again", action: model.retryLive).buttonStyle(PillButtonStyle(light: true))
                    }
                } else {
                    ProgressView().tint(.white)
                    Text("Loading your channels…").font(Theme.bodyBold).foregroundColor(.white)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 190)
            .background(SpeedBackdrop())
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    // MARK: tiles

    private func tiles(columns n: Int) -> some View {
        let sections: [AppSection] = [.live, .guide, .catchup, .movies, .series, .favourites]
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: n)
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(sections) { s in
                HomeTile(section: s, detail: detail(s)) { model.section = s }
            }
        }
    }

    private func detail(_ s: AppSection) -> String {
        func count(_ n: Int?, _ one: String, _ many: String, _ fallback: String) -> String {
            guard let n, n > 0 else { return fallback }
            return "\(n.formatted()) \(n == 1 ? one : many)"
        }
        switch s {
        case .live: return count(model.liveShown.value?.channels.count, "channel", "channels", "Watch now")
        case .movies: return count(model.moviesShown.value?.movies.count, "film", "films", "Films")
        case .series: return count(model.seriesShown.value?.series.count, "series", "series", "Box sets")
        case .guide: return "What's on"
        case .catchup: return "Missed it?"
        case .downloads: return ""
        case .favourites: return count(model.visibleFavourites.count, "saved", "saved", "Saved")
        default: return ""
        }
    }

    // MARK: rows

    @ViewBuilder private var rows: some View {
        if !continueWatching.isEmpty {
            row("Continue watching", more: .recent) {
                ForEach(continueWatching.prefix(20)) { e in EntryCard(entry: e, wide: true) { model.playEntry(e) } }
            }
        }
        #if os(tvOS)
        if !recentChannels.isEmpty {
            row("On your channels now", more: .live) {
                ForEach(recentChannels.prefix(20)) { e in ChannelNowCard(entry: e) { model.playEntry(e) } }
            }
        }
        #endif
        if !model.visibleFavourites.isEmpty {
            row("Favourites", more: .favourites) {
                ForEach(model.visibleFavourites.prefix(20)) { f in FavouriteCard(fav: f) }
            }
        }
        if let films = model.moviesShown.value?.movies, !films.isEmpty {
            row("Films to try", more: .movies) {
                ForEach(films.prefix(20)) { m in
                    NavigationLink { MovieDetailView(movie: m) } label: { PosterCard(title: m.name, image: m.poster, subtitle: m.year) }
                        .buttonStyle(CardButtonStyle())
                }
            }
        }
    }

    private func row<C: View>(_ title: String, more: AppSection, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(Theme.heading).foregroundColor(.white)
                Spacer()
                #if os(iOS)
                Button { model.section = more } label: {
                    Text("See all").font(Theme.small.weight(.semibold)).foregroundColor(Theme.accentBright)
                        .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                #endif
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Theme.gap) { content() }
                    .padding(.vertical, Theme.tv ? 24 : 2)
                    .padding(.horizontal, Theme.pad)
            }
            // Rows run to the edges of the screen.
            .padding(.horizontal, -Theme.pad)
        }
    }
}

// MARK: brand pieces

/// "RiggyIPTV" in the brand's leaning letters.
struct Wordmark: View {
    var size: CGFloat = 24
    var body: some View {
        (Text("Riggy").foregroundColor(.white) + Text("IPTV").foregroundColor(Theme.accentBright))
            .font(.system(size: size, weight: .black)).italic()
            .lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityLabel("RiggyIPTV")
    }
}

/// The brand background: red with slanted speed stripes, like the app icon.
struct SpeedBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.hex(0xF6313A), Theme.hex(0xB80C24), Theme.hex(0x4E0412)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { ctx, size in
                let h = size.height, lean = h * 0.46
                func stripe(_ x: CGFloat, _ w: CGFloat, _ o: Double) {
                    var p = Path()
                    p.move(to: CGPoint(x: x + lean, y: 0)); p.addLine(to: CGPoint(x: x + lean + w, y: 0))
                    p.addLine(to: CGPoint(x: x + w, y: h)); p.addLine(to: CGPoint(x: x, y: h)); p.closeSubpath()
                    ctx.fill(p, with: .color(Theme.hex(0x3D020D, o)))
                }
                stripe(size.width * 0.50, h * 0.42, 0.30)
                stripe(size.width * 0.50 + h * 0.58, h * 0.16, 0.30)
                stripe(size.width * 0.50 + h * 0.86, h * 0.06, 0.30)
            }
        }
        .allowsHitTesting(false)
    }
}

#if os(iOS)
/// A part of the app as a big picture: a camera lens for Live TV, a film reel for Movies, a television for Series.
struct PictureCard: View {
    let title: String
    let detail: String
    let picture: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Color.black
                .overlay { Image(picture).resizable().scaledToFill() }
                .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.88), location: 1)], startPoint: .top, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 23, weight: .bold)).foregroundColor(.white)
                        Text(detail).font(.system(size: 14)).foregroundColor(Theme.muted)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 17).padding(.bottom, 14)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}

/// What you were watching, in one slim bar.
struct ResumeBar: View {
    @EnvironmentObject var model: AppModel
    let entry: WatchEntry
    let action: () -> Void

    var body: some View {
        let live = entry.ref.kind == .live
        let on = live ? model.channel(for: entry.ref).flatMap { model.nowNext($0).0 } : nil
        let left = entry.durationMs > 0 ? max(1, (entry.durationMs - entry.positionMs) / 60_000) : 0
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: "play.fill").font(.system(size: 16, weight: .bold)).foregroundColor(Theme.hex(0x140709)).offset(x: 1)
                    .frame(width: 42, height: 42).background(Circle().fill(Theme.hex(0xF6F2EF)))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(on.map { "\(entry.title): \($0.title)" } ?? entry.title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(live ? "Live" : left > 0 ? "\(left) min left" : "Play").font(.system(size: 14, weight: .medium)).foregroundColor(Theme.muted).fixedSize()
                    }
                    ProgressView(value: min(1, on?.progress(at: nowMs()) ?? entry.progress)).tint(Theme.accentBright)
                        .opacity(live && on == nil ? 0 : 1)
                }
            }
            .padding(.leading, 11).padding(.trailing, 17)
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("\(live ? "Watch" : "Resume") \(entry.title)")
    }
}
#endif

/// The big card at the top of Home: what you were watching, playing again with one tap.
struct SpotlightCard: View {
    @EnvironmentObject var model: AppModel
    let entry: WatchEntry
    let action: () -> Void

    var body: some View {
        let live = entry.ref.kind == .live
        let now = live ? model.channel(for: entry.ref).flatMap { model.nowNext($0).0 } : nil
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    if live {
                        RemoteImage(url: entry.image, fit: true, placeholder: "tv")
                            .padding(6)
                            .frame(width: Theme.tv ? 130 : 78, height: Theme.tv ? 80 : 50)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.35)))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Spacer(minLength: 0)
                    Badge(text: live ? "LIVE" : "CONTINUE", color: .black.opacity(0.45))
                }
                Spacer(minLength: 10)
                Text(now?.title ?? entry.title).font(Theme.title).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading)
                Text(live ? (now == nil ? entry.subtitle : entry.title) : entry.subtitle).font(Theme.small.weight(.semibold)).foregroundColor(.white.opacity(0.85)).lineLimit(1)
                HStack(spacing: 12) {
                    Label(live ? "Watch" : "Resume", systemImage: "play.fill")
                        .font(Theme.bodyBold).foregroundColor(Theme.hex(0xA30A20))
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(Capsule().fill(.white))
                    if let now { ProgressView(value: now.progress(at: nowMs())).tint(.white) }
                    else if entry.progress > 0 { ProgressView(value: min(1, entry.progress)).tint(.white) }
                }
                .padding(.top, 4)
            }
            .padding(Theme.tv ? 32 : 18)
            .frame(maxWidth: .infinity, minHeight: Theme.tv ? 330 : 200, alignment: .leading)
            .background {
                ZStack {
                    SpeedBackdrop()
                    if !live, !entry.image.isBlank {
                        // Film artwork on the right, melting into the red.
                        GeometryReader { g in
                            RemoteImage(url: entry.image, placeholder: "film")
                                .frame(width: g.size.width * 0.55, height: g.size.height)
                                .clipped()
                                .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .init(x: 0.7, y: 0.5)))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("\(live ? "Watch" : "Resume") \(entry.title)")
    }
}

/// One part of the app: icon, name and a short fact.
struct HomeTile: View {
    let section: AppSection
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: section.icon)
                    .font(.system(size: Theme.tv ? 34 : 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: Theme.tv ? 66 : 36, height: Theme.tv ? 66 : 36)
                    .background(RoundedRectangle(cornerRadius: Theme.tv ? 18 : 11, style: .continuous).fill(Theme.sectionGradient(section)))
                    .padding(.bottom, Theme.tv ? 14 : 8)
                Text(section.title).font(Theme.bodyBold).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.75)
                Text(detail).font(Theme.small).foregroundColor(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(Theme.tv ? 24 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("\(section.title), \(detail)")
    }
}

/// A channel you watch, with what's on it right now.
struct ChannelNowCard: View {
    @EnvironmentObject var model: AppModel
    let entry: WatchEntry
    var fluid = false
    let action: () -> Void

    var body: some View {
        let w: CGFloat? = fluid ? nil : Theme.tv ? 330 : 196
        let now = model.channel(for: entry.ref).flatMap { model.nowNext($0).0 }
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ChannelLogo(url: entry.image)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(Theme.small.weight(.bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.85)
                    Text(now?.title ?? entry.subtitle.ifBlank("Live")).font(Theme.small).foregroundColor(Theme.dim).lineLimit(1)
                }
                ProgressView(value: now?.progress(at: nowMs()) ?? 0)
                    .tint(Theme.accentBright).opacity(now == nil ? 0 : 1)
            }
            .padding(12)
            .frame(width: w, alignment: .leading)
            .frame(maxWidth: fluid ? .infinity : nil, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
        }
        .buttonStyle(CardButtonStyle())
    }
}

struct EntryCard: View {
    let entry: WatchEntry
    let wide: Bool
    let action: () -> Void

    var body: some View {
        let w: CGFloat = wide ? (Theme.tv ? 360 : 200) : (Theme.tv ? 220 : 120)
        let h = wide ? w * 9 / 16 : w * 0.62
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    RemoteImage(url: entry.image, fit: !wide, placeholder: wide ? "film" : "tv")
                        .frame(width: w, height: h)
                        .background(Theme.panel2)
                        .clipped()
                    if entry.progress > 0 {
                        Rectangle().fill(Color.black.opacity(0.5)).frame(width: w, height: 5)
                        Rectangle().fill(Theme.accentBright).frame(width: w * entry.progress, height: 5)
                    }
                }
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                Text(entry.title).font(Theme.small.weight(.semibold)).foregroundColor(.white).lineLimit(1).frame(width: w, alignment: .leading)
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
        let live = fav.ref.kind == .live
        let label = VStack(alignment: .leading, spacing: 6) {
            // Channels and films share one height, so a mixed row lines up.
            RemoteImage(url: fav.image, fit: live, placeholder: live ? "tv" : "film")
                .padding(live ? 14 : 0)
                .frame(width: w, height: w * 1.5)
                .background(Theme.panel2)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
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
