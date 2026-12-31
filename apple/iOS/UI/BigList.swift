import SwiftUI
import UIKit

/// A list that is as quick with sixty thousand rows as with twelve. SwiftUI's own lists go through every
/// row whenever anything on the page changes; this one is the system's table, which only knows the rows on
/// the screen, with SwiftUI drawing each of them.
struct BigList<Row: View>: UIViewRepresentable {
    let count: Int
    /// The rows are read again, from the top, when this changes.
    let stamp: String
    /// Only the rows on the screen are drawn again when this changes (what's playing, favourites, the time).
    var pulse = ""
    let height: CGFloat
    /// Rows with another height (titles between channels).
    var tall: (Int) -> CGFloat? = { _ in nil }
    /// The row to have in view; it's gone to whenever `goKey` changes.
    var go: (() -> Int?)?
    var goKey = ""
    var insets = UIEdgeInsets(top: 4, left: 0, bottom: 24, right: 0)
    /// The small player floats over the end of the list.
    var clear = false
    @ViewBuilder let row: (Int) -> Row

    func makeCoordinator() -> Keeper { Keeper(self) }

    func makeUIView(context: Context) -> RowTable {
        let t = RowTable(frame: .zero, style: .plain)
        t.backgroundColor = .clear; t.separatorStyle = .none; t.indicatorStyle = .white
        t.estimatedRowHeight = 0; t.estimatedSectionHeaderHeight = 0; t.estimatedSectionFooterHeight = 0
        t.sectionHeaderTopPadding = 0; t.allowsSelection = false; t.contentInset = insets
        // The heights are known: a row that's drawn again never moves the others.
        t.selfSizingInvalidation = .disabled
        t.keyboardDismissMode = .onDrag
        t.register(RowCell.self, forCellReuseIdentifier: "row"); t.register(RowCell.self, forCellReuseIdentifier: "tall")
        t.dataSource = context.coordinator; t.delegate = context.coordinator
        context.coordinator.table = t
        t.resized = { [weak k = context.coordinator] old in k?.keepInSight(old) }
        t.shown = { [weak k = context.coordinator] in if k?.stale == true { k?.redraw() } }
        t.widened = { [weak k = context.coordinator] in k?.redraw() }
        return t
    }

    func updateUIView(_ t: RowTable, context: Context) {
        let k = context.coordinator, old = k.list
        k.list = self
        // Keeps clear of the small player while it's there.
        let foot = insets.bottom + (clear ? 150 : 0)
        if t.contentInset.bottom != foot { t.contentInset.bottom = foot }
        if old.stamp != stamp || old.count != count { k.reload(top: old.stamp != stamp) }
        else if old.pulse != pulse { k.redraw() }
        if goKey != k.gone { k.gone = goKey; k.reveal(animated: old.stamp == stamp && k.shown) }
    }

    final class Keeper: NSObject, UITableViewDataSource, UITableViewDelegate {
        var list: BigList
        weak var table: RowTable?
        var gone = "\u{0}", shown = false
        /// Something changed while another page lay over the list; it's drawn again when it's back.
        var stale = false
        private var due = false
        init(_ l: BigList) { list = l }

        func reload(top: Bool) {
            guard let t = table else { return }
            guard !t.busy else { DispatchQueue.main.async { [weak self] in self?.reload(top: top) }; return }
            t.reloadData()
            if top { t.setContentOffset(CGPoint(x: 0, y: -t.adjustedContentInset.top), animated: false) }
        }

        /// The rows on the screen again, each in its place, a moment later and all at once.
        func redraw() {
            guard !due else { return }
            due = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.due = false
                guard let t = self.table else { return }
                self.stale = t.window == nil
                if self.stale { return }
                for c in t.visibleCells { if let p = t.indexPath(for: c), p.row < self.list.count { self.fill(c, p.row) } }
            }
        }

        func reveal(animated: Bool) {
            guard let i = list.go?(), i >= 0, i < list.count else { return }
            // Once the table has its size.
            DispatchQueue.main.async { [weak self] in
                guard let self, let t = self.table, i < t.numberOfRows(inSection: 0) else { return }
                t.layoutIfNeeded()
                let r = t.rectForRow(at: IndexPath(row: i, section: 0))
                if self.shown, t.bounds.inset(by: t.adjustedContentInset).contains(r) { return }
                t.scrollToRow(at: IndexPath(row: i, section: 0), at: .middle, animated: animated)
                self.shown = true
            }
        }
        /// The list became shorter, because the picture or the keyboard needs the room: the row that mattered is still to be seen.
        func keepInSight(_ old: CGRect) {
            guard shown, let t = table, let i = list.go?(), i >= 0, i < t.numberOfRows(inSection: 0), old.intersects(t.rectForRow(at: IndexPath(row: i, section: 0))) else { return }
            reveal(animated: true)
        }
        private func fill(_ c: UITableViewCell, _ i: Int) {
            let w = table?.bounds.width ?? 0
            (c as? RowCell)?.show(UIHostingConfiguration { list.row(i).environment(\.rowWidth, w) }.margins(.all, 0).minSize(width: 0, height: 0))
        }
        func tableView(_ t: UITableView, numberOfRowsInSection section: Int) -> Int { list.count }
        func tableView(_ t: UITableView, heightForRowAt p: IndexPath) -> CGFloat {
            // The list may already be a shorter one, a moment before the table hears of it.
            p.row < list.count ? list.tall(p.row) ?? list.height : list.height
        }
        func tableView(_ t: UITableView, cellForRowAt p: IndexPath) -> UITableViewCell {
            // The titles between the rows have cells of their own: what's on one would have to go for what's on the other.
            let c = t.dequeueReusableCell(withIdentifier: p.row < list.count && list.tall(p.row) != nil ? "tall" : "row", for: p)
            fill(c, p.row)
            return c
        }
    }
}

/// A row's cell. What's on it stays there for all the rows that the cell is used for one after another, and only shows
/// something else. Filled the usual way, everything on a cell is thrown away when its row leaves the screen and made anew
/// for the next one, which takes several times as long.
final class RowCell: UITableViewCell {
    private var page: (UIView & UIContentView)?
    #if DEBUG
    /// For comparing: the usual way.
    static var usual = false
    #endif

    override init(style: CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundConfiguration = .clear()
        automaticallyUpdatesBackgroundConfiguration = false
        automaticallyUpdatesContentConfiguration = false
    }
    required init?(coder: NSCoder) { fatalError("not from a file") }

    func show(_ what: some UIContentConfiguration) {
        #if DEBUG
        if Self.usual { contentConfiguration = what; return }
        #endif
        if let page { page.configuration = what; return }
        let p = what.makeContentView()
        p.frame = contentView.bounds; p.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(p); page = p
    }
}

private struct RowWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    /// How wide the rows of the list are; 0 outside of one. A row that knows it has nothing to try out.
    var rowWidth: CGFloat { get { self[RowWidthKey.self] } set { self[RowWidthKey.self] = newValue } }
}

/// Knows when it's in the middle of placing its rows: drawing one of them can bring news for the whole list,
/// and changing the list at that moment would stop the app.
final class RowTable: UITableView {
    private(set) var busy = false
    /// Told what was to be seen of it before it became a good deal shorter.
    var resized: ((CGRect) -> Void)?
    /// It's on the screen (again).
    var shown: (() -> Void)?
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { shown?() } }
    /// It has another width: the rows are set for it.
    var widened: (() -> Void)?
    private var width: CGFloat = 0
    /// What was to be seen the last time its height was at rest. (On its way to another one it changes a little with every picture drawn.)
    private var settled = CGRect.zero, height: CGFloat = 0, due: DispatchWorkItem?
    override func layoutSubviews() {
        busy = true; super.layoutSubviews(); busy = false
        if bounds.width != width { let first = width == 0; width = bounds.width; if !first { widened?() } }
        guard bounds.height != height else { if due == nil { settled = bounds }; return }
        height = bounds.height
        due?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let was = self.settled
            self.due = nil; self.settled = self.bounds
            if was.height - self.bounds.height > 60 { self.resized?(was) }
        }
        due = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
}

/// The time, twice a minute, for everything that shows what's on now.
@MainActor final class Minute: ObservableObject {
    static let shared = Minute()
    @Published private(set) var now = nowMs()
    private init() {
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { Minute.shared.now = nowMs() } }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Minute.shared.now = nowMs() }
        }
    }
}

/// Finds and orders channels and films away from the screen, so a long list never holds it up.
@MainActor final class Shelf<T>: ObservableObject {
    @Published private(set) var items: [T] = []
    @Published private(set) var key = ""
    private var wanted = ""
    private var task: Task<Void, Never>?

    /// `quick` answers at once (nothing to go through); otherwise `make` runs on another thread.
    func want(_ k: String, quick: [T]? = nil, _ make: @escaping @Sendable () -> [T]) {
        guard k != wanted else { return }
        wanted = k
        task?.cancel()
        if let quick { items = quick; key = k; return }
        task = Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { make() }.value
            guard let self, !Task.isCancelled, self.wanted == k else { return }
            self.items = r; self.key = k
        }
    }
}
