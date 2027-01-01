import SwiftUI

// A keyboard with an iPad or an iPhone. Holding the command key shows what there is.

/// A key that does something without a button to be seen.
private struct Key: View {
    let title: String, key: KeyEquivalent, with: EventModifiers, action: () -> Void
    init(_ title: String, _ key: KeyEquivalent, _ with: EventModifiers = [], _ action: @escaping () -> Void) { self.title = title; self.key = key; self.with = with; self.action = action }
    var body: some View { Button(title, action: action).keyboardShortcut(key, modifiers: with) }
}

private struct Unseen<C: View>: View {
    @ViewBuilder let keys: C
    var body: some View { ZStack { keys }.frame(width: 0, height: 0).opacity(0).allowsHitTesting(false).accessibilityHidden(true) }
}

/// From one part of the app to another.
struct AppKeys: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Unseen {
            Key("Home", "1", .command) { go(.home) }
            Key("Live TV", "2", .command) { go(.live) }
            Key("TV Guide", "3", .command) { go(.guide) }
            Key("Movies", "4", .command) { go(.movies) }
            Key("Series", "5", .command) { go(.series) }
            Key("Favourites", "6", .command) { go(.favourites) }
            Key("Downloads", "7", .command) { go(.downloads) }
            Key("Search", "f", .command) { go(.search) }
            Key("Settings", ",", .command) { go(.settings) }
        }
    }
    /// What's playing goes on in the small window.
    private func go(_ s: AppSection) {
        guard model.activePlaylist != nil, model.opening == nil else { return }
        if model.player != nil { model.playerMini = true }
        model.visiting = nil
        model.section = s
    }
}

/// While something fills the screen.
struct PlayerKeys: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    let channels: () -> Void, shrink: () -> Void, shown: () -> Void
    var body: some View {
        Unseen {
            Key(c.playing ? "Pause" : "Play", .space) { c.togglePause(); shown() }
            if c.isLive {
                Key("Previous channel", .upArrow) { c.previous(); shown() }
                Key("Next channel", .downArrow) { c.next(); shown() }
                Key("Channels", "c") { channels() }
                if model.lastChannel != nil { Key("Last channel", "l") { if let s = model.lastSeat() { c.playFromList(s.items, index: s.index) }; shown() } }
            } else if c.items.count > 1 {
                Key("Previous episode", .leftArrow, .command) { c.previous(); shown() }
                Key("Next episode", .rightArrow, .command) { c.next(); shown() }
            }
            if c.canSeek {
                Key("Back \(c.skipBack) seconds", .leftArrow) { c.seek(bySeconds: -c.skipBack); shown() }
                Key("Forward \(c.skipForward) seconds", .rightArrow) { c.seek(bySeconds: c.skipForward); shown() }
            }
            Key(c.fill ? "Show whole picture" : "Fill the screen", "f") { c.fill.toggle() }
            Key("Small window", .escape) { shrink() }
        }
    }
}

#if DEBUG
/// Which ways of waiting for a key work: every letter has one, and it's counted how often it came (`keys` in Tests/engine/run_ios.py).
/// `held`: something on the page has the keys, as a field for typing has.
struct KeysProbe: View {
    let held: Bool
    @State private var came: [String: Int] = [:]
    private func hit(_ k: String) { came[k, default: 0] += 1 }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(held ? "held" : "nobody has the keys").font(.system(size: 22, weight: .bold))
            ForEach(["a, seen", "b, clear", "d, without a size", "e, not to be touched", "g, not said", "h, UIKit's", "any, UIKit's", "esc, \(held ? "as cancel" : "by itself")"], id: \.self) { w in
                Text("\(w): \(came[w.components(separatedBy: ",")[0]] ?? 0)").font(.system(size: 20)).monospacedDigit()
            }
            Button("a") { hit("a") }.keyboardShortcut("a", modifiers: [])
            Button("b") { hit("b") }.keyboardShortcut("b", modifiers: []).opacity(0)
            ZStack { Button("d") { hit("d") }.keyboardShortcut("d", modifiers: []) }.frame(width: 0, height: 0).opacity(0)
            Button("e") { hit("e") }.keyboardShortcut("e", modifiers: []).allowsHitTesting(false)
            Button("g") { hit("g") }.keyboardShortcut("g", modifiers: []).accessibilityHidden(true)
            if held { Button("esc") { hit("esc") }.keyboardShortcut(.cancelAction) } else { Button("esc") { hit("esc") }.keyboardShortcut(.escape, modifiers: []) }
            KeyCatcher(holds: held) { hit($0) }.frame(width: 30, height: 30)
        }
        .foregroundColor(.white).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color.black.ignoresSafeArea())
    }
}
private struct KeyCatcher: UIViewRepresentable {
    let holds: Bool, hit: (String) -> Void
    final class V: UIView {
        var hit: (String) -> Void = { _ in }, holds = false
        override var canBecomeFirstResponder: Bool { holds }
        override func didMoveToWindow() { super.didMoveToWindow(); if holds, window != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.becomeFirstResponder() } } }
        override var keyCommands: [UIKeyCommand]? { [UIKeyCommand(input: "h", modifierFlags: [], action: #selector(key))] }
        @objc func key() { hit("h") }
        override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) { hit("any"); super.pressesBegan(p, with: e) }
    }
    func makeUIView(context: Context) -> V { let v = V(); v.backgroundColor = .red; return v }
    func updateUIView(_ v: V, context: Context) { v.holds = holds; v.hit = hit }
}
#endif
