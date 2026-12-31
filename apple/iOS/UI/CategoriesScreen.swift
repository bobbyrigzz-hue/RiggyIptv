import SwiftUI

/// Settings: the PIN, and which categories are shown and which are locked. They stand under their countries, and a whole country is one touch.
struct CategoriesScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var kind = CategoryKind.live
    @State private var find = ""
    @State private var shelves: [Shelf] = []
    @State private var open: Set<String> = []
    @State private var throwing = false

    /// The categories of one country, or those that don't say where they're from.
    struct Shelf: Identifiable, Equatable, Sendable { let id: String; var name: String, pin: String, groups: [String] }

    var body: some View {
        Group {
            if model.hasPin && !model.parentalUnlocked {
                EmptyScene(art: "lock", title: "Locked", text: "With your PIN you can change what's shown and what's locked.", actionTitle: "Enter PIN") { model.requestUnlock() }
            } else { page }
        }
        .navigationTitle("Categories and PIN").navigationBarTitleDisplayMode(.inline)
        .alert("Remove the PIN?", isPresented: $throwing) {
            Button("Remove", role: .destructive) { model.removePin() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("All categories will be unlocked.") }
    }

    private var page: some View {
        let all = model.allGroups(kind), away = all.reduce(0) { $0 + (model.isHidden(kind, $1) ? 1 : 0) }
        return SoftScroll {
            LazyVStack(alignment: .leading, spacing: 12) {
                pin.padding(.bottom, 14)
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("What's shown").font(.wide(17, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
                        Text(away == 0 ? "What you turn off isn't in your lists, nor in search." : "\(away) of \(all.count) are turned off").font(.system(size: 14)).monospacedDigit().foregroundColor(Theme.dim)
                    }
                    Spacer(minLength: 8)
                    if away > 0 { Button("Show all") { Knock.done(); withAnimation(.easeOut(duration: 0.2)) { model.showAllCategories(kind) } }.buttonStyle(PillButtonStyle()) }
                }
                .padding(.horizontal, 4)
                Segments(options: CategoryKind.allCases.map { ($0, $0.label) }, chosen: kind) { kind = $0 }
                if all.count > 12 { SearchField(text: $find, prompt: "Find a category") }
                if all.isEmpty {
                    LoadingView(text: "Getting the categories…").frame(maxWidth: .infinity).frame(height: 200)
                } else {
                    let hits = shown
                    if hits.isEmpty { Text("Nothing is called that.").font(.system(size: 15)).foregroundColor(Theme.dim).frame(maxWidth: .infinity).padding(.top, 30) }
                    ForEach(hits) { s in
                        // (Just one, or what was looked for, is open anyway.)
                        ShelfPanel(shelf: s, kind: kind, open: shelves.count == 1 || !find.isBlank || open.contains(s.id), folds: shelves.count > 1 && find.isBlank) {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) { if open.contains(s.id) { open.remove(s.id) } else { open.insert(s.id) } }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.pad).padding(.top, 6).padding(.bottom, 44)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .onAppear { model.ensureMovies(); model.ensureSeries() }
        .task(id: "\(kind.rawValue)|\(all.count)|\(all.last ?? "")|\(model.settings.tidyNames)") { await sort(all) }
    }

    /// What's called like that, or everything.
    private var shown: [Shelf] {
        let words = Fmt.fold(find).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return shelves }
        return shelves.compactMap { s in
            let land = Fmt.fold(s.name)
            let g = s.groups.filter { let t = Fmt.fold($0) + " " + land; return words.allSatisfy { t.contains($0) } }
            return g.isEmpty ? nil : Shelf(id: s.id, name: s.name, pin: s.pin, groups: g)
        }
    }

    private func sort(_ all: [String]) async {
        let made = await Task.detached(priority: .userInitiated) { () -> [Shelf] in
            var out: [Shelf] = [], at: [String: Int] = [:]
            for g in all {
                let c = Lands.of(g)
                if let i = at[c] { out[i].groups.append(g) } else { at[c] = out.count; out.append(Shelf(id: c, name: Lands.name(c), pin: c == Lands.rest ? "" : Lands.place(c), groups: [g])) }
            }
            // A few countries of a category or two each are easier to see as one list.
            if out.count < 3 || all.count < 14 { return [Shelf(id: "", name: "", pin: "", groups: all)] }
            // What belongs to no country is at the end.
            return out.filter { $0.id != Lands.rest } + out.filter { $0.id == Lands.rest }
        }.value
        if !Task.isCancelled { shelves = made }
    }

    // MARK: the PIN

    private var pin: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                IconPlate(icon: model.hasPin ? "lock.fill" : "lock.open", size: 42)
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.hasPin ? "Your PIN is on" : "Lock what's not for children").font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    Text(model.hasPin ? "What's locked is out of sight until somebody enters it, and again when you leave the app." : "Choose a PIN, then touch the lock beside a category. Adult ones are locked by themselves.")
                        .font(.system(size: 14.5)).foregroundColor(Theme.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 9) {
                        if model.hasPin {
                            Button("Change it") { model.askNewPin() }.buttonStyle(PillButtonStyle())
                            Button("Remove it") { throwing = true }.buttonStyle(PillButtonStyle(destructive: true))
                        } else { Button("Choose a PIN") { model.askNewPin() }.buttonStyle(PillButtonStyle(primary: true)) }
                    }
                    .padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            if model.hasPin {
                Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6)
                Toggle(isOn: Binding(get: { model.settings.lockAdult }, set: { model.setLockAdult($0) })) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text("Lock adult categories").font(.system(size: 16, weight: .medium)).foregroundColor(.white)
                        Text("Those called Adult, XXX or 18+, new ones too").font(.system(size: 13)).foregroundColor(Theme.dim)
                    }
                }
                .tint(Theme.accent).padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .lacquer(20)
    }
}

private struct ShelfPanel: View {
    @EnvironmentObject var model: AppModel
    let shelf: CategoriesScreen.Shelf
    let kind: CategoryKind
    let open: Bool, folds: Bool
    let turn: () -> Void

    var body: some View {
        let off = shelf.groups.reduce(0) { $0 + (model.isHidden(kind, $1) ? 1 : 0) }
        VStack(spacing: 0) {
            if folds || !shelf.name.isEmpty {
                HStack(spacing: 0) {
                    Button { if folds { Knock.light(); turn() } } label: {
                        HStack(spacing: 12) {
                            if shelf.pin.isEmpty { Image(systemName: "square.grid.2x2").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.metalText).frame(width: 28, height: 28) } else { PlacePin(place: shelf.pin, size: 28) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shelf.name).font(.system(size: 16.5, weight: .semibold)).foregroundColor(off == shelf.groups.count ? Theme.dim : .white).lineLimit(1)
                                Text(off == 0 ? counted(shelf.groups.count, "category", "categories") : off == shelf.groups.count ? "Turned off" : "\(shelf.groups.count - off) of \(shelf.groups.count) shown").font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim)
                            }
                            Spacer(minLength: 6)
                            if folds { Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.dim).rotationEffect(.degrees(open ? 180 : 0)) }
                        }
                        .padding(.leading, 14).padding(.trailing, 12).frame(minHeight: 60).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint(folds ? (open ? "Closes it" : "Shows its categories") : "")
                    Toggle("", isOn: Binding(get: { off < shelf.groups.count }, set: { model.setHidden(kind, shelf.groups, !$0); Knock.chosen() }))
                        .labelsHidden().tint(Theme.accent).padding(.trailing, 15).accessibilityLabel("Everything from \(shelf.name)")
                }
            }
            if open {
                ForEach(Array(shelf.groups.enumerated()), id: \.element) { i, g in
                    if i > 0 || !shelf.name.isEmpty { Rectangle().fill(.white.opacity(0.06)).frame(height: 0.6).padding(.leading, shelf.name.isEmpty ? 16 : 54) }
                    row(g)
                }
            }
        }
        .lacquer(18)
    }

    private func row(_ g: String) -> some View {
        let hidden = model.isHidden(kind, g), locked = model.isLocked(kind, g), itself = model.isLockedAutomatically(g), p = Tidy.group(g)
        return HStack(spacing: 10) {
            if shelf.name.isEmpty, !p.place.isEmpty { PlacePin(place: p.place, size: 22).opacity(hidden ? 0.5 : 1) }
            Text(p.title).font(.system(size: 15.5)).foregroundColor(hidden ? Theme.dim : .white).lineLimit(2).minimumScaleFactor(0.85)
            ForEach(p.tags.prefix(1), id: \.self) { Tag(text: $0) }
            Spacer(minLength: 6)
            if model.hasPin {
                Button { Knock.chosen(); model.setLocked(kind, g, !locked) } label: {
                    Image(systemName: locked ? "lock.fill" : "lock.open").font(.system(size: 15, weight: .medium)).foregroundColor(locked ? Theme.amber : Theme.dim).frame(width: 42, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(itself).opacity(itself ? 0.6 : 1).accessibilityLabel(locked ? "Unlock \(p.title)" : "Lock \(p.title)")
            }
            Toggle("", isOn: Binding(get: { !hidden }, set: { model.setHidden(kind, g, !$0); Knock.chosen() })).labelsHidden().tint(Theme.accent).accessibilityLabel(p.title)
        }
        .padding(.leading, shelf.name.isEmpty ? 16 : 54).padding(.trailing, 15).padding(.vertical, 5).frame(minHeight: 50)
    }
}
