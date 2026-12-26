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
    @ViewBuilder let row: (Int) -> Row

    func makeCoordinator() -> Keeper { Keeper(self) }

    func makeUIView(context: Context) -> UITableView {
        let t = UITableView(frame: .zero, style: .plain)
        t.backgroundColor = .clear; t.separatorStyle = .none; t.indicatorStyle = .white
        t.estimatedRowHeight = 0; t.estimatedSectionHeaderHeight = 0; t.estimatedSectionFooterHeight = 0
        t.sectionHeaderTopPadding = 0; t.allowsSelection = false; t.contentInset = insets
        t.keyboardDismissMode = .onDrag
        t.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        t.dataSource = context.coordinator; t.delegate = context.coordinator
        context.coordinator.table = t
        return t
    }

    func updateUIView(_ t: UITableView, context: Context) {
        let k = context.coordinator, old = k.list
        k.list = self
        if old.stamp != stamp || old.count != count {
            t.reloadData()
            if old.stamp != stamp { t.setContentOffset(CGPoint(x: 0, y: -t.adjustedContentInset.top), animated: false) }
        } else if old.pulse != pulse, let seen = t.indexPathsForVisibleRows, !seen.isEmpty {
            t.reconfigureRows(at: seen)
        }
        if goKey != k.gone { k.gone = goKey; k.reveal(animated: old.stamp == stamp && k.shown) }
    }

    final class Keeper: NSObject, UITableViewDataSource, UITableViewDelegate {
        var list: BigList
        weak var table: UITableView?
        var gone = "\u{0}", shown = false
        init(_ l: BigList) { list = l }

        func reveal(animated: Bool) {
            guard let t = table, let i = list.go?(), i >= 0, i < list.count else { return }
            // Once the table has its size.
            DispatchQueue.main.async { [weak self, weak t] in
                guard let self, let t, i < t.numberOfRows(inSection: 0) else { return }
                t.layoutIfNeeded()
                let r = t.rectForRow(at: IndexPath(row: i, section: 0))
                if self.shown, t.bounds.inset(by: t.adjustedContentInset).contains(r) { return }
                t.scrollToRow(at: IndexPath(row: i, section: 0), at: .middle, animated: animated)
                self.shown = true
            }
        }
        func tableView(_ t: UITableView, numberOfRowsInSection section: Int) -> Int { list.count }
        func tableView(_ t: UITableView, heightForRowAt p: IndexPath) -> CGFloat { list.tall(p.row) ?? list.height }
        func tableView(_ t: UITableView, cellForRowAt p: IndexPath) -> UITableViewCell {
            let c = t.dequeueReusableCell(withIdentifier: "row", for: p)
            c.backgroundColor = .clear; c.selectionStyle = .none
            c.contentConfiguration = UIHostingConfiguration { list.row(p.row) }.margins(.all, 0).minSize(width: 0, height: 0)
            return c
        }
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
    /// Working on something that takes long enough to say so.
    @Published private(set) var busy = false
    private var wanted = ""
    private var task: Task<Void, Never>?

    /// `quick` answers at once (nothing to go through); otherwise `make` runs on another thread.
    func want(_ k: String, quick: [T]? = nil, _ make: @escaping @Sendable () -> [T]) {
        guard k != wanted else { return }
        wanted = k
        task?.cancel()
        if let quick { items = quick; key = k; busy = false; return }
        task = Task { [weak self] in
            let slow = Task { try? await Task.sleep(nanoseconds: 180_000_000); if !Task.isCancelled { self?.busy = true } }
            let r = await Task.detached(priority: .userInitiated) { make() }.value
            slow.cancel()
            guard let self, !Task.isCancelled, self.wanted == k else { return }
            self.items = r; self.key = k; self.busy = false
        }
    }
}
