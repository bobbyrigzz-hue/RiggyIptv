import SwiftUI

/// Without internet: what can be watched all the same.
struct OfflineNote: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    var body: some View {
        if dl.noInternet {
            let n = dl.records.reduce(0) { $0 + ($1.isDone ? 1 : 0) }
            Button { Knock.light(); model.section = .downloads } label: {
                HStack(spacing: 13) {
                    Image(systemName: "wifi.slash").font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.amber)
                        .frame(width: 40, height: 40).background(Circle().fill(Theme.amber.opacity(0.13)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No internet").font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white)
                        Text(n == 0 ? "What you see here was saved earlier" : n == 1 ? "One download is ready to watch" : "\(n) downloads are ready to watch").font(.system(size: 13.5)).foregroundColor(Theme.muted)
                    }
                    .lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    if n > 0 { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.dim) }
                }
                .padding(12).lacquer(18).contentShape(Rectangle())
            }
            .buttonStyle(CardButtonStyle()).disabled(n == 0)
        }
    }
}

/// Before there's a playlist.
struct Welcome: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        EmptyScene(art: "card", title: "Your TV, movies and series in one place", text: "Add the login or link from your TV provider and everything appears here.",
                   actionTitle: "Add a playlist") { model.section = .playlists }
    }
}

/// Home: three big pictures, carry on with one tap, then your channels and what's new.
struct HomeScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    @StateObject private var films = Shelf<Movie>()
    @StateObject private var shows = Shelf<Series>()
    /// A programme of this evening somebody wants to know more about.
    @State private var chosen: GuidePick?

    var body: some View {
        if model.activePlaylist == nil {
            Welcome()
        } else {
            GeometryReader { g in
                page(g.size).overlay(alignment: .bottom) {
                    if let c = chosen {
                        GuideCard(pick: c, low: g.size.height < 420) { withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) { chosen = nil } }
                            .id(c).padding(.horizontal, 10).padding(.bottom, 10).frame(maxWidth: 560)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
                .onAppear(perform: fill)
                .onChange(of: model.moviesShown.value?.movies.count) { _ in fill() }
                .onChange(of: model.seriesShown.value?.series.count) { _ in fill() }
        }
    }

    private func page(_ size: CGSize) -> some View {
        let going = model.goingOn
        let watched = model.visibleHistory.filter { $0.ref.kind == .live }
        // A small phone held sideways is wide too.
        let wide = size.width > 620 || size.width > size.height * 1.3
        return SoftScroll(bars: false) {
            VStack(alignment: .leading, spacing: 30) {
                // The three big cards and what you were watching fill the first screen.
                VStack(spacing: 12) {
                    OfflineNote()
                    EndingNote().frame(maxWidth: .infinity, alignment: .leading)
                    LandsNote()
                    if wide {
                        let h = min(430, max(150, size.height - 74 - 12 - 14))
                        HStack(spacing: 12) { ForEach(Self.big) { card($0, h) } }
                    } else {
                        let h = min(236, max(118, (size.height - 74 - 36 - 14) / 3))
                        ForEach(Self.big) { card($0, h) }
                    }
                    resume(going, watched)
                }
                .padding(.horizontal, Theme.pad)

                let mine = channels(watched)
                if !mine.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Heading(text: "Your channels") { model.section = .live }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: wide ? 190 : 124), spacing: 11)], spacing: 11) { ForEach(mine) { ChannelTile(entry: $0) } }
                    }
                    .padding(.horizontal, Theme.pad)
                }
                TonightRow(refs: evening(mine), chosen: $chosen)
                if going.count > 1 {
                    part("Continue watching", .recent) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) { ForEach(going.prefix(20)) { ContinueCard(line: $0).inRow() } }.padding(.horizontal, Theme.pad).padding(.vertical, 2)
                        }
                    }
                }
                if !films.items.isEmpty {
                    part(films.items[0].added > 0 ? "New movies" : "Movies to try", .movies) {
                        PosterRow(count: films.items.count) { i in
                            let m = films.items[i]
                            DetailLink { FilmScreen(movie: m) } label: { PosterTile(name: m.name, image: m.poster, year: m.year, rating: m.rating, width: 118) }
                        }
                    }
                }
                if !shows.items.isEmpty {
                    part(shows.items[0].added > 0 ? "New series" : "Series to try", .series) {
                        PosterRow(count: shows.items.count) { i in
                            let s = shows.items[i]
                            DetailLink { SeriesPage(series: s) } label: { PosterTile(name: s.name, image: s.poster, year: s.year, rating: s.rating, width: 118) }
                        }
                    }
                }
            }
            .padding(.top, 4).padding(.bottom, 34)
        }
    }

    private func part<V: View>(_ title: String, _ s: AppSection, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Heading(text: title) { model.section = s }.padding(.horizontal, Theme.pad)
            content()
        }
    }

    /// The newest of everything, found away from the screen.
    private func fill() {
        if let l = model.moviesShown.value, let one = l.movies.first { films.want("\(l.movies.count)|\(one.ref.id)") { Self.newest(Self.forEveryone(l.movies, l.groups)) { $0.added } } }
        if let l = model.seriesShown.value, let one = l.series.first { shows.want("\(l.series.count)|\(one.ref.id)") { Self.newest(Self.forEveryone(l.series, l.groups)) { $0.added } } }
    }

    /// The home is what everybody in the room sees.
    nonisolated private static func forEveryone<T: Shelved>(_ all: [T], _ groups: [String]) -> [T] {
        let not = Set(groups.filter(Names.isForAdults))
        return not.isEmpty ? all : all.filter { x in !not.contains(x.group) && !x.also.contains(where: not.contains) }
    }

    nonisolated private static func newest<T>(_ all: [T], _ added: (T) -> Int) -> [T] {
        var top: [(Int, T)] = [], least = 0
        for x in all {
            let a = added(x)
            if top.count == 20, a <= least { continue }
            if a == 0, top.count == 20 { continue }
            let at = top.firstIndex { $0.0 < a } ?? top.count
            top.insert((a, x), at: at)
            if top.count > 20 { top.removeLast() }
            least = top.last?.0 ?? 0
        }
        return top.map(\.1)
    }

    // MARK: the big cards

    private static let big: [AppSection] = [.live, .movies, .series]

    private func card(_ s: AppSection, _ h: CGFloat) -> some View {
        SceneCard(title: s.title, detail: detail(s), picture: s == .live ? "lens" : s == .movies ? "reel" : "tv", height: h) { model.section = s }
    }

    private func detail(_ s: AppSection) -> String {
        func count(_ n: Int?, _ one: String, _ many: String, _ other: String) -> String { n.map { $0 > 0 ? counted($0, one, many) : other } ?? other }
        switch s {
        case .live: return count(model.liveShown.value.map { model.groupCounts[.live]?[AppModel.all] ?? $0.channels.count }, "channel", "channels", "Watch now")
        case .movies: return count(model.moviesShown.value?.movies.count, "movie", "movies", "Movies")
        default: return count(model.seriesShown.value?.series.count, "series", "series", "Box sets")
        }
    }

    // MARK: carrying on

    /// Whichever was watched last, or the first favourite, or the first channel.
    @ViewBuilder private func resume(_ going: [GoingOn], _ watched: [WatchEntry]) -> some View {
        if let e = [going.first, watched.first.map { GoingOn(entry: $0, why: .begun) }].compactMap({ $0 }).max(by: { $0.entry.updatedAt < $1.entry.updatedAt }) ?? channels([]).first.map({ GoingOn(entry: $0, why: .begun) }) {
            ResumeStrip(line: e)
        } else if case .failed(let m) = model.live {
            HStack(spacing: 12) {
                Text(m).font(.system(size: 14)).foregroundColor(Theme.muted).lineLimit(3)
                Spacer(minLength: 0)
                Button("Try again", action: model.retryLive).buttonStyle(PillButtonStyle(primary: true))
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 74).lacquer(21)
        } else {
            Shimmer().frame(height: 74).clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        }
    }

    /// Whose evening is told of: those on the page, and all the favourites besides.
    private func evening(_ mine: [WatchEntry]) -> [MediaRef] {
        var out = mine.map(\.ref), had = Set(out.map(\.key))
        for f in model.visibleFavourites where f.ref.kind == .live && out.count < 30 && had.insert(f.ref.key).inserted { out.append(f.ref) }
        return out
    }

    /// The channels watched most recently, then favourites; before any, the first few of the playlist.
    private func channels(_ watched: [WatchEntry]) -> [WatchEntry] {
        // In 4K and in HD it's still the same channel: the one that was on last stands for both.
        var out: [WatchEntry] = [], seen = Set<String>()
        func add(_ e: WatchEntry) { if out.count < 6, seen.insert(Versions.same(e.title, e.subtitle)).inserted { out.append(e) } }
        for e in watched { if out.count == 6 { break }; add(e) }
        for f in model.visibleFavourites where out.count < 6 && f.ref.kind == .live { add(WatchEntry(ref: f.ref, title: f.title, subtitle: f.group, image: f.image)) }
        for c in (model.liveShown.value?.channels.prefix(40) ?? []) where out.count < 6 && !Names.isHeading(c.name) { add(WatchEntry(ref: c.ref, title: c.name, subtitle: c.group, image: c.logo)) }
        return out
    }
}

/// A part of the app as a big picture: a camera lens for Live TV, a film reel for Movies, a television for Series.
struct SceneCard: View {
    let title: String
    let detail: String
    let picture: String
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button { Knock.light(); action() } label: {
            Color.black
                // The object stands a little above the middle, clear of its name.
                .overlay { LivingPicture(name: picture).padding(.top, -height * 0.14) }
                .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.55), location: 0.74), .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.wide(22, .bold)).foregroundColor(.white)
                        Text(detail).font(.system(size: 14)).monospacedDigit().foregroundColor(Theme.muted)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 18).padding(.bottom, 14)
                }
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay { MetalEdge(radius: 24) }
                .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}

/// What you were watching, in one slim bar.
struct ResumeStrip: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    let line: GoingOn

    var body: some View {
        let entry = line.entry, live = entry.ref.kind == .live
        let on = live ? model.channel(for: entry.ref).flatMap { model.nowNext($0, now: minute.now).0 } : nil
        let title = live ? Tidy.channel(entry.title).title : entry.called.title
        Button { Knock.light(); model.playEntry(entry) } label: {
            HStack(spacing: 13) {
                if live || entry.ref.kind == .catchup { LogoPlate(url: entry.image, name: entry.title, size: 50) }
                else {
                    RemoteImage(url: entry.image, placeholder: "film").frame(width: 40, height: 54).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(on?.title ?? title).font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    Text(live ? (on == nil ? "Carry on watching" : title) : line.short)
                        .font(.system(size: 13)).foregroundColor(line.why == .new ? Theme.accentBright : Theme.dim).lineLimit(1)
                    if on != nil || (!live && entry.progress > 0) { Meter(value: on?.progress(at: minute.now) ?? entry.progress, lit: true, height: 3) }
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 16, weight: .bold)).foregroundColor(Theme.hex(0x16080A)).offset(x: 1)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(LinearGradient(colors: [.white, Theme.hex(0xD8D1CC)], startPoint: .top, endPoint: .bottom)))
            }
            .padding(.leading, 11).padding(.trailing, 13)
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Theme.lacquer))
            .overlay { MetalEdge(radius: 21) }
            .contentShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .contextMenu { if !live { GoingOnActions(model: model, line: line) } }
        .accessibilityLabel(live ? "Watch \(entry.title)" : "\(line.why == .begun ? "Resume" : "Play") \(title), \(line.short)")
    }
}

extension GoingOn {
    /// "58 min left", or which episode comes next.
    var left: String {
        switch why {
        case .new: return "New episode"
        case .next: return "Next episode"
        case .begun:
            let m = entry.durationMs > 0 ? max(1, (entry.durationMs - entry.positionMs) / 60_000) : 0
            return m == 0 ? "" : m >= 60 ? "\(m / 60) h \(m % 60) min left" : "\(m) min left"
        }
    }
    /// The same with the episode it's about, in one line.
    var short: String {
        guard entry.ref.kind == .episode, let p = Kept.place(entry.subtitle) else { return left.isEmpty ? entry.subtitle.plainFacts : left }
        let which = "S\(p.season) E\(p.number)"
        return why == .begun ? [which, left].filter { !$0.isEmpty }.joined(separator: ", ") : "\(left): \(which)"
    }
}

/// What can be done with something under "Continue watching", from a long press.
struct GoingOnActions: View {
    @ObservedObject var model: AppModel
    let line: GoingOn
    var body: some View {
        Button { model.playEntry(line.entry) } label: { Label(line.why == .begun ? "Resume" : "Play", systemImage: "play.fill") }
        if line.why == .begun { Button { model.playEntry(line.entry, fromStart: true) } label: { Label("Start over", systemImage: "arrow.counterclockwise") } }
        Button(role: .destructive) { withAnimation(.easeOut(duration: 0.25)) { model.setAside(line) } } label: { Label("Remove from Continue watching", systemImage: "minus.circle") }
    }
}

/// Something half watched, or the next episode of a series: its poster, lit by its own colours.
struct ContinueCard: View {
    @EnvironmentObject var model: AppModel
    let line: GoingOn
    var body: some View {
        let entry = line.entry, called = entry.called
        Button { Knock.light(); model.playEntry(entry) } label: {
            HStack(spacing: 14) {
                RemoteImage(url: entry.image, placeholder: "film").frame(width: 74, height: 108).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 5) {
                    Text(called.title).font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading)
                    if !called.detail.isBlank { Text(called.detail).font(.system(size: 12.5)).foregroundColor(Theme.muted).lineLimit(1) }
                    Spacer(minLength: 0)
                    if !line.left.isEmpty { Text(line.left).font(.system(size: 12.5, weight: line.why == .begun ? .regular : .semibold)).monospacedDigit().foregroundColor(line.why == .new ? Theme.accentBright : line.why == .next ? .white : Theme.muted) }
                    if line.why == .begun { Meter(value: entry.progress, lit: true, height: 3) }
                }
                .padding(.vertical, 5)
                Spacer(minLength: 0)
            }
            .padding(11)
            .frame(width: 282, height: 130)
            .background {
                // White lettering at the foot of a poster would leave a grey mist there.
                Theme.panel.overlay { SoftPicture(url: entry.image).opacity(0.62) }
                    .overlay(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: UnitPoint(x: 0.5, y: 0.2), endPoint: .bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .contextMenu { GoingOnActions(model: model, line: line) }
        .accessibilityLabel("\(line.why == .begun ? "Resume" : "Play") \(called.title), \(line.short)")
    }
}
