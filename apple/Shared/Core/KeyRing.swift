import Foundation

/// The key that everything saved is locked with: where it's kept, and how it gets to somebody's next phone. What's saved comes there by
/// itself, with the phone's own backup. But without its key nobody can read it, and the key isn't in every backup: so there's a copy of
/// it in the person's iCloud Keychain.
struct KeyRing {
    enum Found: Equatable { case key(Data), none, shut }
    /// The phone's keychain. What's `across` is on the person's other devices too, by iCloud, where that's turned on.
    struct Chest {
        /// `shut` when the phone doesn't say, as after a restart until it's unlocked for the first time.
        var read: (_ name: String, _ across: Bool) -> Found
        var put: (_ name: String, _ across: Bool, _ key: Data) -> Bool
        /// A key that was meant for one phone may go along to the next.
        var loosen: (_ name: String) -> Void
        var remove: (_ name: String, _ across: Bool) -> Void
    }
    /// Where everything else is, by its name.
    struct Shelf {
        var names: () -> [String]
        var read: (String) -> String?
        var write: (String, String?) -> Void
    }
    let chest: Chest, shelf: Shelf
    /// A key's own name, made from what's in it: the same key is there only once.
    let called: (Data) -> String
    let fresh: () -> Data

    static let local = "data-key"
    /// What's saved, and what was saved on the phone before this one and can't be read yet. And what their keys are called.
    static let kept = "rgy.v1.", aside = "rgy.before."
    static let note = "rgy.key", asideNote = "rgy.before-key"

    /// Nil as long as the phone doesn't give it. A new one is only made when there's really none.
    func key() -> Data? {
        switch chest.read(Self.local, false) {
        case .shut: return nil
        case .key(let k):
            share(k)
            return k
        case .none:
            if let id = shelf.read(Self.note) {
                // This is another phone, with what was saved on the one before.
                switch chest.read(across(id), true) {
                case .key(let k) where called(k) == id:
                    _ = chest.put(Self.local, false, k)
                    return k
                case .shut: return nil
                default: putAside(id)
                }
            }
            let k = fresh()
            _ = chest.put(Self.local, false, k)
            share(k)
            return k
        }
    }

    private func across(_ id: String) -> String { Self.local + "-" + id }

    /// Once for every key: a copy of it is there for the next phone.
    private func share(_ k: Data) {
        let id = called(k), was = shelf.read(Self.note)
        guard was != id else { return }
        chest.loosen(Self.local)
        guard chest.put(across(id), true, k) else { return }
        shelf.write(Self.note, id)
    }

    /// The key hasn't come with it. That can take a while: until then nothing may be written over it.
    private func putAside(_ id: String) {
        for n in shelf.names() where n.hasPrefix(Self.aside) { shelf.write(n, nil) }
        for n in shelf.names() where n.hasPrefix(Self.kept) { shelf.write(Self.aside + n.dropFirst(Self.kept.count), shelf.read(n)); shelf.write(n, nil) }
        shelf.write(Self.asideNote, id)
        shelf.write(Self.note, nil)
    }

    /// Something from the phone before is there, and only its key is missing.
    var waits: Bool { shelf.read(Self.asideNote) != nil }

    /// Takes it back when the key has come, in place of what has been saved since. The key it opens with.
    func comeBack() -> Data? {
        guard let id = shelf.read(Self.asideNote), case .key(let k) = chest.read(across(id), true), called(k) == id else { return nil }
        for n in shelf.names() where n.hasPrefix(Self.kept) { shelf.write(n, nil) }
        for n in shelf.names() where n.hasPrefix(Self.aside) { shelf.write(Self.kept + n.dropFirst(Self.aside.count), shelf.read(n)); shelf.write(n, nil) }
        if let new = shelf.read(Self.note), new != id { chest.remove(across(new), true) }
        chest.remove(Self.local, false)
        _ = chest.put(Self.local, false, k)
        shelf.write(Self.note, id)
        shelf.write(Self.asideNote, nil)
        return k
    }

    /// Everything is erased, here and in iCloud.
    func forget() {
        for n in [Self.note, Self.asideNote] {
            if let id = shelf.read(n) { chest.remove(across(id), true) }
            shelf.write(n, nil)
        }
        for n in shelf.names() where n.hasPrefix(Self.kept) || n.hasPrefix(Self.aside) { shelf.write(n, nil) }
        chest.remove(Self.local, false)
    }
}
