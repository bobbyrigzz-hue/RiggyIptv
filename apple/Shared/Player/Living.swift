#if DEBUG
import Foundation

/// Which of the large things are still there, for the self test. When nothing plays any more, none of a player's should be.
enum Living {
    private struct One { weak var it: AnyObject?; let name: String }
    private nonisolated(unsafe) static var all: [One] = []
    private static let lock = NSLock()
    static func born(_ them: AnyObject...) { lock.lock(); for o in them { all.append(One(it: o, name: "\(type(of: o))")) }; lock.unlock() }
    /// How many there are of each kind.
    static var counts: [String: Int] {
        lock.lock(); defer { lock.unlock() }
        all.removeAll { $0.it == nil }
        return Dictionary(grouping: all, by: \.name).mapValues(\.count)
    }
    static var told: String { let c = counts; return c.isEmpty ? "nothing" : c.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ") }
}
#endif
