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
