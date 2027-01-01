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
        if model.visiting != nil { model.visiting = nil }
        model.section = s
    }
}

/// Keys that belong to a page: a view that holds them as a field for typing does. Without it iOS takes the arrows and escape for itself, on an
/// iPad to go from button to button.
private struct KeyPost: UIViewRepresentable {
    struct Command { let title: String, input: String; var with: UIKeyModifierFlags = []; let action: () -> Void }
    let commands: [Command]

    final class Post: UIView {
        var commands: [Command] = []
        private var heard: [NSObjectProtocol] = []
        override var canBecomeFirstResponder: Bool { true }
        override var keyCommands: [UIKeyCommand]? {
            commands.indices.map { i in
                let k = UIKeyCommand(title: commands[i].title, action: #selector(hit(_:)), input: commands[i].input, modifierFlags: commands[i].with, propertyList: i)
                k.wantsPriorityOverSystemBehavior = true
                return k
            }
        }
        @objc private func hit(_ k: UIKeyCommand) { if let i = k.propertyList as? Int, commands.indices.contains(i) { commands[i].action() } }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            heard.forEach(NotificationCenter.default.removeObserver); heard = []
            guard window != nil else { return }
            // Also after something was typed over it.
            heard = [UIResponder.keyboardDidHideNotification, UITextField.textDidEndEditingNotification].map { n in
                NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.take() } }
            }
            take()
        }
        private func take() { DispatchQueue.main.async { [weak self] in if let self, self.window != nil, !self.isFirstResponder { self.becomeFirstResponder() } } }
        override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { false }
    }
    func makeUIView(context: Context) -> Post { let v = Post(); v.commands = commands; v.isAccessibilityElement = false; return v }
    func updateUIView(_ v: Post, context: Context) { v.commands = commands }
}

/// While something fills the screen.
struct PlayerKeys: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    let channels: () -> Void, shrink: () -> Void, shown: () -> Void
    var body: some View { KeyPost(commands: all).frame(width: 1, height: 1).accessibilityHidden(true) }

    private var all: [KeyPost.Command] {
        typealias K = KeyPost.Command
        var k = [K(title: c.playing ? "Pause" : "Play", input: " ") { c.togglePause(); shown() }]
        if c.isLive {
            k += [K(title: "Previous channel", input: UIKeyCommand.inputUpArrow) { c.previous(); shown() }, K(title: "Next channel", input: UIKeyCommand.inputDownArrow) { c.next(); shown() }, K(title: "Channels", input: "c") { channels() }]
            if model.lastChannel != nil { k.append(K(title: "Last channel", input: "l") { if let s = model.lastSeat() { c.playFromList(s.items, index: s.index) }; shown() }) }
        } else if c.items.count > 1 {
            k += [K(title: "Previous episode", input: UIKeyCommand.inputLeftArrow, with: .command) { c.previous(); shown() }, K(title: "Next episode", input: UIKeyCommand.inputRightArrow, with: .command) { c.next(); shown() }]
        }
        if c.canSeek {
            k += [K(title: "Back \(c.skipBack) seconds", input: UIKeyCommand.inputLeftArrow) { c.seek(bySeconds: -c.skipBack); shown() }, K(title: "Forward \(c.skipForward) seconds", input: UIKeyCommand.inputRightArrow) { c.seek(bySeconds: c.skipForward); shown() }]
        }
        return k + [K(title: c.fill ? "Show whole picture" : "Fill the screen", input: "f") { c.fill.toggle() }, K(title: "Small window", input: UIKeyCommand.inputEscape) { shrink() }]
    }
}

#if DEBUG
/// Which ways of waiting for a key work: every letter has one, and it's counted how often it came (`keys` in Tests/engine/run_ios.py).
/// `held`: something on the page has the keys, as in the player.
struct KeysProbe: View {
    let held: Bool
    @State private var came: [String: Int] = [:]
    private func hit(_ k: String) { came[k, default: 0] += 1 }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(held ? "held" : "nobody has the keys").font(.system(size: 22, weight: .bold))
            ForEach(["a, seen", "b, clear", "d, without a size", "e, not to be touched", "g, not said", "esc", "up", "down"], id: \.self) { w in
                Text("\(w): \(came[w.components(separatedBy: ",")[0]] ?? 0)").font(.system(size: 20)).monospacedDigit()
            }
            Button("a") { hit("a") }.keyboardShortcut("a", modifiers: [])
            Button("b") { hit("b") }.keyboardShortcut("b", modifiers: []).opacity(0)
            ZStack { Button("d") { hit("d") }.keyboardShortcut("d", modifiers: []) }.frame(width: 0, height: 0).opacity(0)
            Button("e") { hit("e") }.keyboardShortcut("e", modifiers: []).allowsHitTesting(false)
            Button("g") { hit("g") }.keyboardShortcut("g", modifiers: []).accessibilityHidden(true)
            // The arrows and escape: SwiftUI's way, and the one that the player has.
            if held {
                KeyPost(commands: [.init(title: "esc", input: UIKeyCommand.inputEscape) { hit("esc") }, .init(title: "up", input: UIKeyCommand.inputUpArrow) { hit("up") }, .init(title: "down", input: UIKeyCommand.inputDownArrow) { hit("down") }]).frame(width: 1, height: 1)
            } else {
                Button("esc") { hit("esc") }.keyboardShortcut(.cancelAction)
                Button("up") { hit("up") }.keyboardShortcut(.upArrow, modifiers: []); Button("down") { hit("down") }.keyboardShortcut(.downArrow, modifiers: [])
            }
        }
        .foregroundColor(.white).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color.black.ignoresSafeArea())
    }
}
#endif
