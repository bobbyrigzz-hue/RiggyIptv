import SwiftUI
import UIKit

/// Over the picture on top of the "Simple list". Its buttons and what's on come with a touch and go again after a moment, so that it can
/// be watched there. A second touch fills the screen, and a flick across it changes the channel.
struct StageControls: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    @ObservedObject private var minute = Minute.shared
    let channel: Channel?
    /// Made small to leave room for the keyboard.
    let small: Bool
    /// The picture is on a television: there's nothing here that they'd be in the way of.
    var stays = false
    let play: (ChannelVersion) -> Void
    let open: () -> Void, close: () -> Void
    @State private var lit = true
    @State private var touches = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.001)
                .onTapGesture { if lit || small || c.error != nil { open() } else { light() } }
                .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global).onEnded { v in
                    let dx = v.translation.width
                    guard c.isLive, c.items.count > 1, abs(dx) > 50, abs(dx) > abs(v.translation.height) * 1.5 else { return }
                    Knock.chosen(); if dx < 0 { c.next() } else { c.previous() }
                })
                .accessibilityLabel("Fill the screen").accessibilityAddTraits(.isButton)
            if !small {
                if let e = c.error { wrong(e) }
                else if let s = c.struggle, let v = c.lighter { lighter(v, s.words).transition(.opacity) }
                else if lit || UIAccessibility.isVoiceOverRunning { controls.transition(.opacity) }
                else if c.buffering, let t = waiting { word(t) }
            }
        }
        .onAppear { light() }
        .onChange(of: stays) { _ in light() }
        .onChange(of: c.current?.id) { _ in light() }
        .onChange(of: c.playing) { on in if on { light(again: false) } }
        .onChange(of: c.buffering) { on in if !on { light(again: false) } }
        #if DEBUG
        // For a picture of them.
        .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { n in if n.object as? String == "stage" { lit = true; touches += 1 } }
        #endif
    }

    /// The buttons are there for a few seconds. (Until it plays, they stay.)
    private func light(again: Bool = true) {
        if again { withAnimation(.easeOut(duration: 0.18)) { lit = true } }
        touches += 1
        let now = touches
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) {
            guard touches == now, c.playing, !c.buffering, !stays else { return }
            withAnimation(.easeOut(duration: 0.3)) { lit = false }
        }
    }

    private var waiting: String? { c.providerBusy ? "Waiting for your provider…" : c.reconnecting ? "Reconnecting…" : c.tooSlow == nil ? nil : "Coming in too slowly" }

    private func word(_ t: String) -> some View {
        Text(t).font(.system(size: 13, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 13).frame(height: 30).background(Capsule().fill(.black.opacity(0.55)))
            .offset(y: 44).allowsHitTesting(false)
    }

    // MARK: the buttons

    private var controls: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.12), location: 0.34), .init(color: .black.opacity(0.18), location: 0.55), .init(color: .black.opacity(0.82), location: 1)],
                           startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            VStack(spacing: 0) {
                HStack(spacing: 2) {
                    button("arrow.up.left.and.arrow.down.right", "Fill the screen", 34, open)
                    if c.behindLive {
                        Button { Knock.light(); c.goLive(); light() } label: {
                            Text("Go live").font(.system(size: 13, weight: .bold)).foregroundColor(.white).padding(.horizontal, 13).frame(height: 32).background { RedLacquer(radius: 16, glow: false) }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    if (c.usingAV || (c.usingAlt && c.altKind == .riggy)) && c.pip.possible { button("pip.enter", "Picture in picture", 34) { c.pip.start() } }
                    button("xmark", "Stop and close", 34, close)
                }
                Spacer(minLength: 0)
                words.allowsHitTesting(false)
            }
            .padding(6)
            HStack(spacing: 14) {
                if c.isLive {
                    if c.items.count > 1 { button("chevron.up", "Previous channel", 42) { c.previous() } }
                } else if c.canSeek { button("gobackward.\(c.skipBack)", "Back \(c.skipBack) seconds", 42) { c.seek(bySeconds: -c.skipBack); light() } }
                // (A ring goes round there while it's coming.)
                button(c.playing ? "pause.fill" : "play.fill", c.playing ? "Pause" : "Play", 56) { c.togglePause(); light() }.opacity(c.buffering ? 0 : 1)
                if c.isLive {
                    if c.items.count > 1 { button("chevron.down", "Next channel", 42) { c.next() } }
                } else if c.canSeek { button("goforward.\(c.skipForward)", "Forward \(c.skipForward) seconds", 42) { c.seek(bySeconds: c.skipForward); light() } }
            }
            .offset(y: -6)
        }
    }

    private func button(_ icon: String, _ label: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button { Knock.light(); action() } label: {
            Image(systemName: icon).font(.system(size: size * 0.39, weight: .bold)).foregroundColor(.white).morphs(icon)
                .frame(width: size, height: size).background(Circle().fill(Color.black.opacity(0.46))).overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.7))
                .padding(max(4, (46 - size) / 2)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// What's on, from when to when, and how far along it is.
    private var words: some View {
        let on = channel.flatMap { model.nowNext($0, now: minute.now).0 }
        let name = channel.map { Tidy.channel($0.name).title } ?? c.current?.entry.called.title ?? ""
        let film = c.current?.entry.called.detail ?? ""
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(on?.title ?? name).font(.system(size: 15.5, weight: .bold)).foregroundColor(.white).lineLimit(1)
                let t = pictureTag(c.videoSize)
                if !t.isEmpty { Tag(text: t, strong: true) }
                Spacer(minLength: 0)
            }
            if let on { Text("\(name), until \(Fmt.clock(on.stop, use24h: model.settings.use24h))").font(.system(size: 13)).foregroundColor(Theme.muted).lineLimit(1) }
            else if c.canSeek { Text([film, "\(Fmt.duration(c.positionMs)) of \(Fmt.duration(c.durationMs))"].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.muted).lineLimit(1) }
            if on != nil || c.canSeek { Meter(value: on?.progress(at: minute.now) ?? c.fraction, lit: true, height: 3).padding(.top, 3) }
        }
        .shadow(color: .black.opacity(0.5), radius: 4)
        .padding(.horizontal, 9).padding(.bottom, 7)
    }

    // MARK: when something's wrong

    private func wrong(_ text: String) -> some View {
        let said = c.failure(text)
        return ZStack {
            Color.black.opacity(0.72).allowsHitTesting(false)
            VStack(spacing: 9) {
                Text(said.title).font(.wide(15.5, .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                Text(said.why).font(.system(size: 13.5)).foregroundColor(Theme.muted).lineLimit(3).minimumScaleFactor(0.85)
                HStack(spacing: 9) {
                    Button("Try again") { c.retry() }.buttonStyle(PillButtonStyle(primary: true))
                    if let v = c.instead { Button(v.picture.isEmpty ? "Other version" : "Try \(v.picture)") { play(v) }.buttonStyle(PillButtonStyle()) }
                    else if c.items.count > 1 { Button("Next") { c.next() }.buttonStyle(PillButtonStyle()) }
                }
                .padding(.top, 3)
            }
            .multilineTextAlignment(.center).padding(.horizontal, 44)
            VStack { HStack { Spacer(); button("xmark", "Stop and close", 34, close) }; Spacer() }.padding(6)
        }
    }

    /// The line can't carry this picture, and the provider has the channel with a lighter one.
    private func lighter(_ v: ChannelVersion, _ words: String) -> some View {
        ZStack {
            Color.black.opacity(0.62).allowsHitTesting(false)
            VStack(spacing: 9) {
                Text("This channel comes in too slowly").font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
                Text(words).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.muted).lineLimit(2)
                HStack(spacing: 9) {
                    Button(v.picture.isEmpty ? "Watch a lighter one" : "Watch in \(v.picture)") { play(v) }.buttonStyle(PillButtonStyle(primary: true))
                    Button("Not now") { Knock.light(); withAnimation(.easeOut(duration: 0.2)) { c.putUp() } }.buttonStyle(PillButtonStyle())
                }
                .padding(.top, 3)
            }
            .multilineTextAlignment(.center).padding(.horizontal, 24)
        }
    }
}

extension PlayerController {
    /// What isn't playing, and why. (The title says that it isn't, so the text only has to say why.)
    func failure(_ text: String) -> (title: String, why: String) {
        let called = current?.title ?? "", name = isLive ? Tidy.channel(called).title : Tidy.film(called).title
        return (name.isBlank ? "This isn't playing" : "\(name) isn't playing", ["This channel couldn't be played. ", "This video couldn't be played. "].reduce(text) { $0.replacingOccurrences(of: $1, with: "") })
    }
}
