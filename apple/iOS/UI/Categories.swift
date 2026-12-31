import SwiftUI

/// The categories of the last few lists, sorted out once.
@MainActor enum Trees {
    private static var kept: [(groups: [String], tidy: Bool, tree: CategoryTree)] = []
    static func of(_ groups: [String]) -> CategoryTree {
        if let k = kept.first(where: { $0.tidy == Tidy.on && $0.groups == groups }) { return k.tree }
        let t = CategoryTree(groups) { Tidy.group($0) }
        kept.append((groups, Tidy.on, t))
        if kept.count > 4 { kept.removeFirst() }
        return t
    }
    private static var sorted: [(groups: [String], order: GroupOrder, tidy: Bool, all: [String])] = []
    /// All of them in one list, sorted once.
    static func inOrder(_ groups: [String], _ order: GroupOrder) -> [String] {
        if order == .sent { return groups }
        if let k = sorted.first(where: { $0.order == order && $0.tidy == Tidy.on && $0.groups == groups }) { return k.all }
        let all = of(groups).inOrder(groups, order) { Tidy.group($0) }
        sorted.append((groups, order, Tidy.on, all))
        if sorted.count > 4 { sorted.removeFirst() }
        return all
    }
    /// Those with what was typed in their name or their country's. What they're found by is made once.
    static func found(_ text: String, in groups: [String]) -> [String] {
        if said.groups != groups || said.tidy != Tidy.on { said = (groups, Tidy.on, groups.map { CategoryTree.words($0, Tidy.group($0)) }) }
        return CategoryTree.found(text, in: groups, said: said.words)
    }
    private static var said: (groups: [String], tidy: Bool, words: [String]) = ([], true, [])
}

extension AppModel {
    static let favouritesGroup = "★ Favourites"

    /// What a category is called on the screen.
    func groupTitle(_ g: String, in s: AppSection) -> String {
        if g == Self.all {
            switch s {
            case .movies: return "All movies"
            case .series: return "All series"
            default: return "All channels"
            }
        }
        if g == Self.favouritesGroup { return "Favourites" }
        if g == Self.recent { return "Recently watched" }
        return Tidy.group(g).title
    }
}

/// The categories, between the menu and what's in them.
struct CategoryRail: View {
    @EnvironmentObject var model: AppModel
    let groups: [String]
    var extra: [String] = []
    @Binding var selected: String
    let section: AppSection
    let width: CGFloat
    /// The country that's open; the others show only their names.
    @State private var open: String?

    private var slim: Bool { width < 130 }

    var body: some View {
        let tree = Trees.of(groups)
        ScrollViewReader { proxy in
            SoftScroll(bars: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(extra + [AppModel.all], id: \.self) { row($0, model.groupTitle($0, in: section)) }
                    if tree.flat {
                        ForEach(groups, id: \.self) { row($0, tree.title($0)) }
                    } else {
                        ForEach(tree.branches) { b in
                            branch(b)
                            if open == b.place { ForEach(b.groups, id: \.self) { row($0, tree.title($0, in: b), inside: true) } }
                        }
                    }
                    if !tree.flat || model.lands != nil { LandsLine(slim: slim).padding(.top, 6) }
                    ParentalChip().padding(8)
                }
                .padding(.vertical, 6)
                .padding(.bottom, 24)
            }
            .onAppear {
                if open == nil { open = tree.branches.first { $0.groups.contains(selected) }?.place }
                DispatchQueue.main.async { proxy.scrollTo(selected, anchor: .center) }
            }
        }
        .frame(width: width)
        .overlay(alignment: .trailing) {
            LinearGradient(colors: [.clear, .white.opacity(0.10), .white.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom).frame(width: 0.7)
        }
    }

    private func branch(_ b: CategoryTree.Branch) -> some View {
        let isOpen = open == b.place
        let holds = !isOpen && b.groups.contains(selected)
        return Button {
            Knock.light()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { open = isOpen ? "\u{0}" : b.place }
        } label: {
            HStack(spacing: slim ? 7 : 10) {
                if !b.place.isEmpty { PlacePin(place: b.place, size: slim ? 17 : 20) }
                Text(CategoryTree.title(b.place, short: slim)).font(.system(size: slim ? 13 : 15, weight: .semibold))
                    .foregroundColor(isOpen || holds ? .white : Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if holds { Circle().fill(Theme.accentBright).frame(width: 5, height: 5) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundColor(Theme.dim)
                    .rotationEffect(.degrees(isOpen ? 0 : -90))
            }
            .padding(.leading, 10).padding(.trailing, slim ? 7 : 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CategoryTree.title(b.place, short: false))
        .accessibilityValue(isOpen ? "Open" : "\(b.groups.count) categories")
    }

    private func row(_ g: String, _ title: String, inside: Bool = false) -> some View {
        let on = g == selected
        return Button {
            guard !on else { return }
            Knock.chosen()
            selected = g
        } label: {
            HStack(spacing: 6) {
                if g == AppModel.favouritesGroup { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundColor(on ? .white : Theme.accentBright) }
                Text(title).font(.system(size: slim ? 13 : 15, weight: on ? .semibold : .regular))
                    .foregroundColor(on ? .white : Theme.muted)
                    // One long word gets smaller; it's never broken in two.
                    .lineLimit(title.contains(" ") ? 2 : 1).minimumScaleFactor(title.contains(" ") ? 0.85 : 0.7).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !slim, let n = model.groupCounts[section]?[g] {
                    Text(n.formatted()).font(.system(size: 12)).monospacedDigit().foregroundColor(on ? .white.opacity(0.8) : Theme.dim)
                }
            }
            .padding(.leading, inside ? (slim ? 13 : 22) : 12).padding(.trailing, slim ? 5 : 12)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background { if on { Chosen(radius: 11) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 5).padding(.trailing, slim ? 4 : 8)
        .id(g)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Every category on a page of its own, with a field to find one.
struct CategorySheet: View {
    @EnvironmentObject var model: AppModel
    let groups: [String]
    var extra: [String] = []
    let selected: String
    let section: AppSection
    let pick: (String) -> Void
    @State private var open: String?
    @State private var text = ""

    var body: some View {
        let tree = Trees.of(groups)
        let find = Fmt.fold(text.trimmed)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if groups.count > 8 { SearchField(text: $text, prompt: "Find a category").padding(.bottom, 8) }
                    if !find.isEmpty {
                        let hits = groups.filter { Fmt.fold($0).contains(find) || Fmt.fold(Names.country(Tidy.group($0).place)).contains(find) }
                        ForEach(hits, id: \.self) { row($0, model.groupTitle($0, in: section), place: true) }
                        if hits.isEmpty { Text("No category with this name.").font(.system(size: 15)).foregroundColor(Theme.dim).padding(16) }
                    } else {
                        ForEach(extra + [AppModel.all], id: \.self) { row($0, model.groupTitle($0, in: section)) }
                        if tree.flat {
                            ForEach(groups, id: \.self) { row($0, tree.title($0)) }
                        } else {
                            ForEach(tree.branches) { b in
                                branch(b)
                                if open == b.place { ForEach(b.groups, id: \.self) { row($0, tree.title($0, in: b), inside: true, place: b.place == CategoryTree.vip) } }
                            }
                        }
                        if !tree.flat || model.lands != nil { LandsLine(big: true).padding(.top, 6) }
                        ParentalChip().padding(12)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 26).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .onAppear {
                if open == nil { open = tree.branches.first { $0.groups.contains(selected) }?.place }
                DispatchQueue.main.async { proxy.scrollTo(selected, anchor: .center) }
            }
        }
        .sheetLook([.medium, .large])
    }

    private func branch(_ b: CategoryTree.Branch) -> some View {
        let isOpen = open == b.place
        return Button {
            Knock.light()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { open = isOpen ? "\u{0}" : b.place }
        } label: {
            HStack(spacing: 12) {
                if !b.place.isEmpty { PlacePin(place: b.place, size: 24) }
                Text(CategoryTree.title(b.place, short: false)).font(.system(size: 17, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(b.groups.count)").font(.system(size: 14)).monospacedDigit().foregroundColor(Theme.dim)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.dim).rotationEffect(.degrees(isOpen ? 0 : -90))
            }
            .padding(.horizontal, 14).frame(minHeight: 50).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(_ g: String, _ title: String, inside: Bool = false, place: Bool = false) -> some View {
        let on = g == selected
        let p = Tidy.group(g), pin = Names.pin(p)
        return Button { Knock.chosen(); pick(g) } label: {
            HStack(spacing: 10) {
                if place, !pin.isEmpty, !inside || pin != CategoryTree.vip { PlacePin(place: pin, size: 20) }
                if g == AppModel.favouritesGroup { Image(systemName: "heart.fill").font(.system(size: 14)).foregroundColor(Theme.accentBright) }
                Text(title).font(.system(size: 17, weight: on ? .semibold : .regular)).foregroundColor(on ? .white : Theme.muted)
                    .lineLimit(2).multilineTextAlignment(.leading)
                // Not when the name already says it, to tell it from another one.
                ForEach(p.tags.prefix(1).filter { !title.hasSuffix($0) }, id: \.self) { Tag(text: $0) }
                Spacer(minLength: 8)
                if let n = model.groupCounts[section]?[g] { Text(n.formatted()).font(.system(size: 14)).monospacedDigit().foregroundColor(on ? .white.opacity(0.8) : Theme.dim) }
            }
            .padding(.leading, inside ? 50 : 16).padding(.trailing, 14)
            .frame(minHeight: 48)
            .background { if on { Chosen(radius: 12) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(g)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The name of the chosen category; a tap shows all of them.
struct CategoryButton: View {
    @EnvironmentObject var model: AppModel
    let group: String
    let section: AppSection
    var count: Int?
    let action: () -> Void
    var body: some View {
        let p = Tidy.group(group)
        Button { Knock.light(); action() } label: {
            HStack(spacing: 8) {
                if !p.place.isEmpty { PlacePin(place: Names.pin(p), size: 18) }
                let name = Text(model.groupTitle(group, in: section)).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                // The name comes first: where there's no room for both, the number goes.
                ViewThatFits(in: .horizontal) {
                    if let count { HStack(spacing: 8) { name.lineLimit(1); Text(count.formatted()).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim) }.fixedSize() }
                    name.lineLimit(1).minimumScaleFactor(0.8)
                }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundColor(Theme.dim)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 42)
            .background(Capsule().fill(Theme.lacquer)).overlay(Capsule().strokeBorder(Theme.metal, lineWidth: 0.8))
            .contentShape(Capsule())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityHint("Shows every category")
    }
}

/// Looks for a film or series by name, on the page that lists them. It stands below the page's name, or beside it
/// where there's room.
struct LookField: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.verticalSizeClass) private var height
    let section: AppSection
    /// Whether this one is the one beside the name.
    let beside: Bool
    @FocusState private var typing: Bool

    var body: some View {
        if (size == .regular || height == .compact) == beside {
            SearchField(text: $model.looking, prompt: section == .movies ? "Search movies" : "Search series", focus: $typing, height: beside ? 40 : 44)
                .frame(maxWidth: beside ? 320 : .infinity)
        }
    }
}

/// A field to type in, on dark glass.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var focus: FocusState<Bool>.Binding?
    var height: CGFloat = 48
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.dim)
            field.font(.system(size: 17)).foregroundColor(.white).textFieldStyle(.plain)
                .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundColor(Theme.dim).frame(width: 32, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(height: height)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.hex(0x0B090A)))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8))
    }
    @ViewBuilder private var field: some View {
        let t = TextField("", text: $text, prompt: Text(prompt).foregroundColor(Theme.dim))
        if let focus { t.focused(focus) } else { t }
    }
}

extension View {
    /// Sheets are black lacquer too.
    func sheetLook(_ detents: Set<PresentationDetent>) -> some View { modifier(SheetLook(detents: detents)) }
}

private struct SheetLook: ViewModifier {
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dismiss) private var dismiss
    let detents: Set<PresentationDetent>

    func body(content: Content) -> some View {
        // Held sideways a sheet fills the screen and can't be pulled down, so there it has a button.
        let v = content
            .padding(.trailing, height == .compact ? 58 : 0)
            .overlay(alignment: .topTrailing) {
                if height == .compact { RoundGlass(icon: "xmark", label: "Close", size: 44) { dismiss() }.padding(.top, 14).padding(.trailing, 6) }
            }
            .background(FilmBackground()).presentationDetents(detents).presentationDragIndicator(.visible).preferredColorScheme(.dark)
        if #available(iOS 16.4, *) { v.presentationCornerRadius(30).presentationBackground { FilmBackground() } } else { v }
    }
}
