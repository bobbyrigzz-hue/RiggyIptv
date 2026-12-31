import SwiftUI

// Only the countries somebody watches (see Lands). The largest playlists have channels from a hundred of them.

/// A few flags, one over the other's edge.
private struct FlagRow: View {
    let codes: [String]
    var size: CGFloat = 30
    var body: some View {
        HStack(spacing: -size * 0.32) {
            ForEach(Array(codes.prefix(3).enumerated()), id: \.offset) { i, c in
                PlacePin(place: Lands.place(c), size: size).background(Circle().fill(Theme.hex(0x131011)).padding(-2)).zIndex(Double(3 - i))
            }
        }
    }
}

/// Asked once, on the home page of a huge playlist.
struct LandsNote: View {
    @EnvironmentObject var model: AppModel
    @State private var flags: [String] = []
    var body: some View {
        if let n = model.manyLands {
            HStack(spacing: 0) {
                Button { Knock.light(); model.choosingLands = true } label: {
                    HStack(spacing: 12) {
                        if flags.isEmpty { Image(systemName: "globe").font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.metalText).frame(width: 40, height: 40) } else { FlagRow(codes: flags, size: 27) }
                        VStack(alignment: .leading, spacing: 2) {
                            // (A small phone has room for fewer words.)
                            ViewThatFits(in: .horizontal) { Text("Choose your countries"); Text("Your countries?") }.font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white)
                            ViewThatFits(in: .horizontal) { Text("Your lists get much shorter"); Text("For shorter lists") }.font(.system(size: 13.5)).foregroundColor(Theme.muted)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 14).frame(minHeight: 62).contentShape(Rectangle())
                    .accessibilityElement(children: .combine).accessibilityHint("This playlist has \(n.channels.formatted()) channels from \(n.lands) countries")
                }
                .buttonStyle(CardButtonStyle())
                Button { Knock.light(); withAnimation(.easeOut(duration: 0.25)) { model.keepsAllLands() } } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.dim).frame(width: 46, height: 46).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Keep all countries")
            }
            .lacquer(18)
            .task {
                let groups = model.live.value?.groups ?? [], watched = model.landsWatched
                flags = await Task.detached(priority: .utility) {
                    var there: [Lands.Land] = [], had: Set<String> = [Lands.rest]
                    for g in groups { let c = Lands.of(g); if had.insert(c).inserted { there.append(.init(code: c, channels: 1)) } }
                    let first = Lands.likely(there, region: Home.region, languages: Locale.preferredLanguages, watched: watched)
                    return Array((first + there.map(\.code).filter { !first.contains($0) && !$0.hasPrefix("~") }).prefix(3))
                }.value
            }
        }
    }
}

private enum Home {
    static var region: String { Locale.current.region?.identifier ?? "" }
}

/// At the end of the categories: whose they are.
struct LandsLine: View {
    @EnvironmentObject var model: AppModel
    var slim = false, big = false
    var body: some View {
        let chosen = model.lands
        Button { Knock.light(); model.choosingLands = true } label: {
            HStack(spacing: slim ? 7 : 10) {
                Image(systemName: "globe").font(.system(size: big ? 19 : slim ? 14 : 16, weight: .medium)).foregroundColor(Theme.dim).frame(width: big ? 24 : slim ? 17 : 20)
                VStack(alignment: .leading, spacing: slim ? 5 : 2) {
                    Text(chosen == nil ? "Choose countries" : "Countries").font(.system(size: big ? 17 : slim ? 13 : 15, weight: .medium)).foregroundColor(Theme.muted).lineLimit(2)
                    if let chosen {
                        // Where there's no room for their names there are their flags.
                        let some = chosen.filter { $0 != Lands.rest }
                        if slim { HStack(spacing: 4) { ForEach(some.prefix(some.count > 4 ? 3 : 4), id: \.self) { PlacePin(place: Lands.place($0), size: 15) }; if some.count > 4 { Text("+\(some.count - 3)").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.dim) } } }
                        else { Text(Lands.words(chosen)).font(.system(size: big ? 14 : 12)).foregroundColor(Theme.dim).lineLimit(2) }
                    }
                }
                .multilineTextAlignment(.leading).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.leading, big ? 14 : 10).padding(.trailing, big ? 14 : slim ? 5 : 12)
            .frame(maxWidth: .infinity, minHeight: big ? 50 : 44)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.6).padding(.horizontal, 10) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chosen.map { "Countries: \(Lands.words($0))" } ?? "Choose countries")
        .accessibilityHint("Shows only the countries you watch")
    }
}

/// All of them with their flags. A tap chooses one, and nothing changes before the button is pressed.
struct LandsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var all: [Lands.Land] = []
    /// Those that stand in front: this phone's country, and where what's watched comes from.
    @State private var first: [String] = []
    @State private var chosen: Set<String> = []
    @State private var rest = true
    @State private var text = ""

    var body: some View {
        let find = Fmt.fold(text.trimmed), low = height == .compact
        let shown = all.filter { !$0.along && $0.code != Lands.rest }
        // One or two in a row of their own would look lost: then they only stand in front of the others.
        let apart = first.count > 2
        let hits = find.isEmpty ? shown.filter { !first.contains($0.code) } : shown.filter { Fmt.fold(Lands.name($0.code)).contains(find) || Fmt.fold(Lands.place($0.code)) == find }
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Which countries do you watch?").font(.wide(low ? 19 : 23, .bold)).foregroundColor(.white).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text("Pick yours. What's from the others stays out of your lists, the guide and search. Your favourites always stay.").font(.system(size: 15)).foregroundColor(Theme.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                    if all.isEmpty {
                        LoadingView(text: "Counting…").frame(maxWidth: .infinity).frame(height: 240)
                    } else {
                        if shown.count > 12 { SearchField(text: $text, prompt: "Find a country") }
                        let front = find.isEmpty ? first.compactMap { c in shown.first { $0.code == c } } : []
                        if apart, !front.isEmpty { grid(front) }
                        if !hits.isEmpty { grid((apart ? [] : front) + hits.sorted { Lands.name($0.code).localizedCaseInsensitiveCompare(Lands.name($1.code)) == .orderedAscending }) }
                        else if !find.isEmpty { Text("This playlist has nothing from there.").font(.system(size: 15)).foregroundColor(Theme.dim) }
                        if find.isEmpty, let r = all.first(where: { $0.code == Lands.rest }) { others(r) }
                    }
                }
                .padding(.horizontal, 18).padding(.top, low ? 16 : 30).padding(.bottom, 24)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
            if !all.isEmpty { foot(shown) }
        }
        .sheetLook([.large])
        .task { await load() }
    }

    private func load() async {
        let there = await model.landsThere()
        first = Lands.likely(there, region: Home.region, languages: Locale.preferredLanguages, watched: model.landsWatched)
        if let had = model.lands {
            chosen = Set(had).subtracting([Lands.rest]); rest = had.contains(Lands.rest)
            for c in had where c != Lands.rest && !first.contains(c) { first.append(c) }
        } else {
            // What's watched is a good beginning.
            chosen = Set(model.landsWatched).intersection(first)
        }
        withAnimation(.easeOut(duration: 0.2)) { all = there }
    }

    private var codes: [String] { all.map(\.code).filter { chosen.contains($0) }.sorted { (first.firstIndex(of: $0) ?? 99) < (first.firstIndex(of: $1) ?? 99) } + (rest ? [Lands.rest] : []) }

    private func grid(_ lands: [Lands.Land]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 102, maximum: 150), spacing: 10)], spacing: 10) { ForEach(lands) { tile($0) } }
    }

    private func tile(_ l: Lands.Land) -> some View {
        let on = chosen.contains(l.code)
        return Button {
            Knock.chosen()
            withAnimation(.easeOut(duration: 0.15)) { if on { chosen.remove(l.code) } else { chosen.insert(l.code) } }
        } label: {
            VStack(spacing: 9) {
                PlacePin(place: Lands.place(l.code), size: 42)
                    .overlay(alignment: .bottomTrailing) {
                        if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .bold)).symbolRenderingMode(.palette).foregroundStyle(.white, Theme.accentBright).background(Circle().fill(.black).padding(1)).offset(x: 6, y: 4) }
                    }
                VStack(spacing: 2) {
                    Text(Lands.name(l.code)).font(.system(size: 13.5, weight: .semibold)).foregroundColor(on ? .white : Theme.muted).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                    Text(l.channels > 0 ? counted(l.channels, "channel", "channels") : l.films > 0 ? counted(l.films, "movie", "movies") : counted(l.series, "series", "series"))
                        .font(.system(size: 11.5)).monospacedDigit().foregroundColor(on ? .white.opacity(0.75) : Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(minHeight: 49, alignment: .top)
            }
            .padding(.top, 14).padding(.bottom, 8).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background { if on { Chosen(radius: 18, light: false) } else { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.lacquer) } }
            .overlay { if !on { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.8) } }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// Categories that don't say where they're from.
    private func others(_ r: Lands.Land) -> some View {
        Toggle(isOn: $rest) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text("Everything else").font(.system(size: 16.5, weight: .medium)).foregroundColor(.white)
                Text("\(r.channels > 0 ? counted(r.channels, "channel", "channels") : counted(r.films + r.series, "title", "titles")) in categories that don't name a country").font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Theme.accent).padding(.horizontal, 15).padding(.vertical, 12).lacquer(18)
    }

    private func foot(_ shown: [Lands.Land]) -> some View {
        let some = !chosen.isEmpty && chosen.count < shown.count, s = Lands.sum(all, .init(codes))
        let much = [s.channels > 0 ? counted(s.channels, "channel", "channels") : "", s.films > 0 ? counted(s.films, "movie", "movies") : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        return VStack(spacing: 6) {
            BigButton(icon: some ? "checkmark" : "globe", title: some ? "Show " + (chosen.count == 1 ? Lands.words(codes) : "these \(chosen.count)") : "Show all countries", detail: some ? much : "") {
                let had = model.lands
                if some { if had != codes { model.setLands(codes); model.show("\(Lands.words(codes)): \(much)") } } else if had != nil { model.setLands(nil); model.show("All countries are shown") } else { model.keepsAllLands() }
                dismiss()
            }
            if some { Button("Show all countries") { Knock.light(); if model.lands != nil { model.setLands(nil) } else { model.keepsAllLands() }; dismiss() }.font(.system(size: 15, weight: .medium)).foregroundColor(Theme.muted).buttonStyle(.plain).frame(minHeight: 36) }
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, height == .compact ? 8 : 4)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) { LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom).frame(height: 0.8) }
        .background(Theme.hex(0x0D0A0B, 0.6).ignoresSafeArea())
    }
}
