import AVFoundation
import SwiftUI
import UIKit

// The iPhone's screen is on a television, by Screen Mirroring or through a cable. What's watched fills the television then, and the
// phone in the hand is the remote. While nothing plays the television shows the phone, as iOS does by itself.

/// The television's side of the app, for iOS 27, which wants to know who that is. (Before that SwiftUI doesn't ask: see `Television.init`.)
final class TvSceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ s: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) { if let s = s as? UIWindowScene { Television.shared.came(s) } }
    func sceneDidDisconnect(_ s: UIScene) { Television.shared.went(s) }
}

@MainActor final class Television: ObservableObject {
    static let shared = Television()
    /// There is one.
    @Published private(set) var there = false
    /// Whose picture fills it. Nil while it shows the phone.
    @Published private(set) var player: PlayerController?
    /// Where somebody is dragging a film to on the phone, until they let go.
    @Published var scrub: Double?
    /// It was closed. What comes next may already be on its way.
    @Published private(set) var leaving = false
    private var scene: UIWindowScene?
    private var window: UIWindow?
    private weak var wants: PlayerController?
    private weak var model: AppModel?

    private init() {
        // iOS says when there is one, and when it's gone.
        let c = NotificationCenter.default
        c.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { n in MainActor.assumeIsolated { if let s = n.object as? UIWindowScene, s.session.role == .windowExternalDisplayNonInteractive { Television.shared.came(s) } } }
        c.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { n in MainActor.assumeIsolated { if let s = n.object as? UIScene { Television.shared.went(s) } } }
        c.addObserver(forName: UIScreen.modeDidChangeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Television.shared.fits() } }
    }

    func came(_ s: UIWindowScene) {
        guard s !== scene else { return }
        // As sharp as the television is, if iOS has begun with less than that.
        func dots(_ m: UIScreenMode?) -> CGFloat { m.map { $0.size.width * $0.size.height } ?? 0 }
        if s.session.role == .windowExternalDisplayNonInteractive, let best = s.screen.preferredMode ?? s.screen.availableModes.max(by: { dots($0) < dots($1) }), dots(best) > dots(s.screen.currentMode) { s.screen.currentMode = best }
        scene = s; there = true
        look()
        if wants == nil, model?.settings.fillsTv == true { model?.show("Your TV is ready. What you play fills it.") }
    }
    func went(_ s: UIScene) {
        guard s === scene else { return }
        scene = nil; there = false
        look()
    }

    /// Something plays that can be shown there, or not any more.
    func fill(with c: PlayerController, _ on: Bool, model m: AppModel) {
        model = m
        if on { wants = c; leaving = false; look() }
        else if wants === c {
            wants = nil; leaving = true
            // The television doesn't show the phone for the moment between two channels.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.look() }
        }
    }
    /// The app is there. (The television may have been there before it.)
    func meet(_ m: AppModel) {
        model = m; announce()
        if scene == nil, let s = Self.scenes.first(where: { $0.session.role == .windowExternalDisplayNonInteractive }) { came(s) }
    }
    private static var scenes: [UIWindowScene] { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene } }
    private func fits() { if let window, let scene, scene.session.role == .windowExternalDisplayNonInteractive, window.frame != scene.screen.bounds { window.frame = scene.screen.bounds } }

    private func look() {
        let c = scene == nil ? nil : wants
        guard c !== player || (c != nil && window?.windowScene !== scene) else { return }
        let before = player
        if let c, let scene, let model {
            let w = window.flatMap { $0.windowScene === scene ? $0 : nil } ?? UIWindow(windowScene: scene)
            let page = UIHostingController(rootView: TvPage(c: c).environmentObject(model))
            page.view.backgroundColor = .black
            w.overrideUserInterfaceStyle = .dark
            #if DEBUG
            if let front = pretended {
                let b = scene.screen.bounds, k = min(b.width, b.height * 16 / 9)
                w.frame = CGRect(x: (b.width - k) / 2, y: (b.height - k * 9 / 16) / 2, width: k, height: k * 9 / 16)
                w.windowLevel = front ? .alert : UIWindow.Level(rawValue: -1); w.isUserInteractionEnabled = false
            }
            #endif
            // Said first: the place on the phone doesn't ask for the picture any more when the one on the television does.
            player = c
            w.rootViewController = page
            w.isHidden = false
            window = w
        } else {
            player = nil
            window?.isHidden = true; window?.rootViewController = nil; window?.windowScene = nil
            window = nil
        }
        scrub = nil
        for p in [before, player] { p?.changedScreen(outside: p === player) }
    }

    // MARK: iOS 27

    private var promise: AnyObject?
    /// From iOS 27 on, an app has to say beforehand that it has something for a television. It's asked for by its name, because the tools
    /// that this app is built with don't know it yet (UIViewController.registerSceneAccessory).
    private func announce() {
        guard #available(iOS 27.0, *), promise == nil,
              let kind = NSClassFromString("UISceneAccessory") as? NSObject.Type,
              let root = Self.scenes.first(where: { $0.session.role == .windowApplication })?.windows.first(where: { $0.rootViewController != nil })?.rootViewController else { return }
        let make = NSSelectorFromString("externalNonInteractiveSceneAccessoryWithConfiguration:"), register = NSSelectorFromString("registerSceneAccessory:")
        guard kind.responds(to: make), root.responds(to: register) else { return }
        let how = UISceneConfiguration(name: nil, sessionRole: .windowExternalDisplayNonInteractive)
        how.delegateClass = TvSceneDelegate.self
        guard let accessory = kind.perform(make, with: how)?.takeUnretainedValue() else { return }
        promise = root.perform(register, with: accessory)?.takeUnretainedValue()
    }

    #if DEBUG
    /// For pictures and tests where there is no television: a window on the phone itself is taken for one, in front of everything or
    /// behind it.
    private var pretended: Bool?
    func pretend(_ on: Bool, front: Bool = false) {
        if let scene { went(scene) }
        pretended = nil
        // Where the simulator has a real one, that's switched on and off.
        if on, let real = Self.scenes.first(where: { $0.session.role == .windowExternalDisplayNonInteractive }) { return came(real) }
        guard on, let s = Self.scenes.first(where: { $0.session.role == .windowApplication }) else { return }
        pretended = front
        came(s)
    }
    /// Which screens there are, and what has a window on them.
    static func report() -> String {
        scenes.map { (s: UIWindowScene) -> String in
            let w = s.windows.map { "\(type(of: $0))\($0.isHidden ? " (hidden)" : "") \(Int($0.bounds.width))x\(Int($0.bounds.height)) with \($0.rootViewController.map { String(describing: type(of: $0)).prefix(60).description } ?? "nothing")" }
            return "\(s.session.role.rawValue) on \(Int(s.screen.bounds.width))x\(Int(s.screen.bounds.height)) at \(s.screen.scale), \(s.activationState == .foregroundActive ? "active" : "state \(s.activationState.rawValue)"), delegate \(s.delegate.map { String(describing: type(of: $0)) } ?? "none"): " + (w.isEmpty ? "no window" : w.joined(separator: "; ")) + (s.session.role == .windowApplication ? "" : "; modes \(s.screen.availableModes.map { "\(Int($0.size.width))x\(Int($0.size.height))" }), best \(s.screen.preferredMode.map { "\($0.size)" } ?? "-"), now \(s.screen.currentMode.map { "\($0.size)" } ?? "-")")
        }.joined(separator: "\n") + "\nfilled: \(shared.player != nil), there: \(shared.there), the engine's picture is \(shared.showsPicture ? "" : "not ")on it"
    }
    var showsPicture: Bool { window != nil && window?.isHidden == false && player?.riggy.view.window === window }
    #endif
}

/// Hands a player's picture to the television while there is one.
struct GoesToTv: ViewModifier {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    func body(content: Content) -> some View {
        content
            .onAppear { Television.shared.fill(with: c, fits, model: model) }
            .onChange(of: fits) { Television.shared.fill(with: c, $0, model: model) }
            .onDisappear { Television.shared.fill(with: c, false, model: model) }
    }
    /// Our own player and Apple's can be shown on another screen. With the others the television goes on showing the phone.
    private var fits: Bool { model.settings.fillsTv && (c.usingAV || (c.usingAlt && c.altKind == .riggy)) }
}

// MARK: - on the television

/// Everything is as large as the television needs it: sizes are meant for 1080 lines.
private struct TvPage: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    @ObservedObject private var tv = Television.shared
    /// What's on is written over the picture for a moment.
    @State private var told = true
    @State private var turns = 0
    /// Until the first picture of something new is there.
    @State private var fresh = true

    var body: some View {
        let mine = tv.player === c, ch = c.isLive ? c.current.flatMap { model.channel(for: $0.ref) } : nil
        GeometryReader { g in
            let u = g.size.height / 1080
            ZStack {
                Color.black
                if c.usingAV { AVSurface(player: c.av, pip: c.pip, fill: c.fill, away: !mine) }
                else { RiggySurface(engine: c.riggy, pip: c.pip, fill: c.fill, away: !mine, shape: c.shape) }
                if fresh, !c.isLive, c.error == nil, let art = c.current?.image, !art.isBlank {
                    SoftPicture(url: art).opacity(0.5).overlay(RadialGradient(colors: [.clear, .black.opacity(0.8)], center: .center, startRadius: 100 * u, endRadius: 1000 * u)).transition(.opacity)
                }
                words(g.size, u, raised: bar)
                if let e = c.error { wrong(e, u) } else {
                    if c.buffering { waiting(u) }
                    if bar { TvBar(c: c, channel: ch, u: u, scrub: tv.scrub).padding(.horizontal, 84 * u).padding(.bottom, 64 * u).frame(maxHeight: .infinity, alignment: .bottom).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    if let s = c.upNextSeconds { next(s, u) }
                }
                if tv.leaving { Color.black }
            }
        }
        .ignoresSafeArea()
        .onAppear { fresh = c.videoSize == .zero; tell() }
        .onChange(of: c.current?.id) { _ in fresh = true; tell() }
        .onChange(of: c.buffering) { on in if !on, fresh { withAnimation(.easeOut(duration: 0.4)) { fresh = false }; tell() } }
        .onChange(of: c.playing) { _ in tell(3) }
        .onChange(of: tv.scrub == nil) { _ in tell(3) }
        .onChange(of: c.jumps) { _ in tell(3) }
    }

    private var bar: Bool { told || fresh || tv.scrub != nil || (!c.playing && !c.buffering) }
    private func tell(_ secs: Double = 6) {
        turns += 1
        let now = turns
        withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { told = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { if turns == now { withAnimation(.easeIn(duration: 0.35)) { told = false } } }
    }

    @ViewBuilder private func words(_ size: CGSize, _ u: CGFloat, raised: Bool) -> some View {
        if !c.usingAV, c.currentSubtitle >= 0, c.error == nil {
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                let text = c.riggy.subtitleText
                if !text.isEmpty {
                    Words(text: text, size: 54 * u * model.settings.words.times, boxed: model.settings.wordsBoxed)
                        .padding(.horizontal, 160 * u).padding(.bottom, (raised ? 330 : 70) * u)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }

    private func waiting(_ u: CGFloat) -> some View {
        let said = c.providerBusy ? "Waiting for your provider…" : c.reconnecting ? "Reconnecting…" : c.tooSlow.map { "Coming in too slowly: \($0)" }
        return Spinner(size: 104 * u).frame(width: 104 * u, height: 104 * u)
            .overlay(alignment: .top) {
                if let said { Text(said).font(.system(size: 30 * u, weight: .semibold)).monospacedDigit().foregroundColor(.white).padding(.horizontal, 34 * u).frame(height: 70 * u).background(Capsule().fill(.black.opacity(0.66))).fixedSize().offset(y: 140 * u) }
            }
    }

    /// What can be done about it is on the phone.
    private func wrong(_ text: String, _ u: CGFloat) -> some View {
        let said = c.failure(text)
        return VStack(spacing: 22 * u) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 52 * u, weight: .semibold)).foregroundColor(Theme.amber)
            Text(said.title).font(.wide(48 * u, .bold)).foregroundColor(.white)
            Text(said.why).font(.system(size: 32 * u)).foregroundColor(Theme.muted)
        }
        .multilineTextAlignment(.center).padding(.horizontal, 240 * u)
    }

    private func next(_ s: Int, _ u: CGFloat) -> some View {
        let n = c.items.indices.contains(c.index + 1) ? c.items[c.index + 1] : nil
        return VStack(alignment: .leading, spacing: 10 * u) {
            Text("Next episode in \(s)").font(.system(size: 28 * u, weight: .semibold)).monospacedDigit().foregroundColor(Theme.muted)
            Text(n?.title ?? "").font(.wide(34 * u, .bold)).foregroundColor(.white).lineLimit(2)
        }
        .padding(.horizontal, 40 * u).padding(.vertical, 30 * u).frame(maxWidth: 760 * u, alignment: .leading)
        .modifier(TvPlate(u: u))
        .padding(84 * u).padding(.bottom, bar ? 220 * u : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

/// The dark plate that words stand on over a television's picture.
private struct TvPlate: ViewModifier {
    let u: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 40 * u, style: .continuous)
        content.background(shape.fill(LinearGradient(colors: [Theme.hex(0x1A1415, 0.93), Theme.hex(0x0A0808, 0.93)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(Theme.metal, lineWidth: max(1, 2 * u)))
            .shadow(color: .black.opacity(0.5), radius: 30 * u, y: 12 * u)
    }
}

/// What's on, along the bottom, as a good set-top box says it.
private struct TvBar: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    @ObservedObject private var minute = Minute.shared
    let channel: Channel?
    let u: CGFloat
    let scrub: Double?

    var body: some View {
        let still = !c.playing && !c.buffering
        HStack(spacing: 38 * u) {
            if let channel {
                if channel.number > 0 { Text(verbatim: "\(channel.number)").font(.wide(76 * u, .bold)).monospacedDigit().foregroundStyle(Theme.metalText).lineLimit(1).fixedSize() }
                LogoPlate(url: channel.logo, name: channel.name, size: 128 * u)
            }
            if still { Image(systemName: "pause.fill").font(.system(size: 56 * u, weight: .bold)).foregroundColor(.white) }
            VStack(alignment: .leading, spacing: 13 * u) {
                HStack(spacing: 18 * u) {
                    let t = Tidy.channel(c.current?.title ?? "").title
                    Text(channel.map { Tidy.channel($0.name).title } ?? (c.isLive ? t : c.current?.entry.called.title ?? "")).font(.wide(40 * u, .bold)).foregroundColor(.white).lineLimit(1)
                    let tag = pictureTag(c.videoSize)
                    if !tag.isEmpty {
                        Text(tag).font(.system(size: 21 * u, weight: .bold)).foregroundColor(Theme.ivory).padding(.horizontal, 10 * u).padding(.vertical, 4 * u)
                            .overlay(RoundedRectangle(cornerRadius: 8 * u, style: .continuous).strokeBorder(.white.opacity(0.6), lineWidth: max(1, 1.6 * u))).fixedSize()
                    }
                    Spacer(minLength: 0)
                    Text(Fmt.clock(minute.now, use24h: model.settings.use24h)).font(.system(size: 34 * u, weight: .medium)).monospacedDigit().foregroundColor(Theme.muted).fixedSize()
                }
                if c.isLive { programmes } else { film }
            }
        }
        .padding(.horizontal, 46 * u).padding(.vertical, 38 * u)
        .modifier(TvPlate(u: u))
    }

    @ViewBuilder private var programmes: some View {
        let (now, next) = channel.map { model.nowNext($0, now: minute.now) } ?? (nil, nil)
        if let now {
            Text(now.title).font(.system(size: 34 * u)).foregroundColor(Theme.ivory).lineLimit(1)
            HStack(spacing: 22 * u) {
                Text(Fmt.clock(now.start, use24h: model.settings.use24h)).fixedSize()
                Meter(value: now.progress(at: minute.now), lit: true, height: 8 * u)
                Text(Fmt.clock(now.stop, use24h: model.settings.use24h)).fixedSize()
            }
            .font(.system(size: 27 * u, weight: .medium)).monospacedDigit().foregroundColor(Theme.muted)
        }
        if let next { Text("Next at \(Fmt.clock(next.start, use24h: model.settings.use24h)): \(next.title)").font(.system(size: 27 * u)).foregroundColor(Theme.dim).lineLimit(1) }
    }

    @ViewBuilder private var film: some View {
        let more = c.current?.entry.called.detail ?? ""
        if !more.isEmpty { Text(more).font(.system(size: 32 * u)).foregroundColor(Theme.muted).lineLimit(1) }
        if c.canSeek {
            let at = scrub ?? c.fraction
            HStack(spacing: 22 * u) {
                Text(Fmt.duration(Int(at * Double(c.durationMs)))).fixedSize()
                Meter(value: at, lit: true, height: (scrub == nil ? 8 : 14) * u)
                Text(Fmt.duration(c.durationMs)).fixedSize()
            }
            .font(.system(size: 28 * u, weight: .medium)).monospacedDigit().foregroundColor(scrub == nil ? Theme.muted : .white)
        }
    }
}

// MARK: - on the phone meanwhile

/// In the picture's place on the phone while the television has it: its light, and what it is.
struct OnTheTv: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    let channel: Channel?
    /// The small window, and whether buttons lie in its middle.
    let mini: Bool, buttons: Bool

    var body: some View {
        GeometryReader { g in
            let low = g.size.height < 560
            ZStack {
                Theme.hex(0x0B0809)
                if !c.isLive, let art = c.current?.image, !art.isBlank { SoftPicture(url: art).opacity(0.34) }
                RoomLight(reach: 1, large: !mini)
                if mini {
                    if buttons { Color.black.opacity(0.35); sign(12.5).padding(.top, 13).frame(maxHeight: .infinity, alignment: .top) }
                    else {
                        Color.black.opacity(0.35)
                        VStack(spacing: 9) { if g.size.height > 130 { art(min(76, g.size.height * 0.3)) }; sign(g.size.width < 230 ? 12 : 13.5) }
                    }
                } else {
                    // Light in the middle, dark where the words are.
                    LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.12), location: 0.3), .init(color: .black.opacity(0.3), location: 0.6), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom)
                    VStack(spacing: 20) {
                        if !low { art(min(190, g.size.height * 0.19)) }
                        sign(15)
                    }
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, low ? 62 : max(74, g.size.height * 0.135))
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("The picture is on your TV")
    }

    @ViewBuilder private func art(_ h: CGFloat) -> some View {
        if let channel { LogoPlate(url: channel.logo, name: channel.name, size: h * 0.78).shadow(color: .black.opacity(0.5), radius: 16, y: 8) }
        else if let i = c.current, !i.image.isBlank {
            RemoteImage(url: i.image, placeholder: "film").frame(width: h * (i.ref.kind == .episode ? 1.5 : 2.0 / 3), height: h).clipShape(RoundedRectangle(cornerRadius: h * 0.08, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: h * 0.08, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8)).shadow(color: .black.opacity(0.6), radius: 18, y: 9)
        }
    }

    private func sign(_ size: CGFloat) -> some View {
        HStack(spacing: size * 0.5) {
            Image(systemName: "tv").font(.system(size: size, weight: .semibold)).foregroundColor(Theme.accentBright)
            Text("On your TV").font(.system(size: size, weight: .semibold)).foregroundColor(.white)
        }
        .padding(.horizontal, size * 0.95).frame(height: size * 2.2).background(Capsule().fill(.black.opacity(0.4))).overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.7)).fixedSize()
    }
}

/// The remote's screen gets nearly dark when it hasn't been touched for a while. The touch that wakes it does nothing else.
struct Rests: ViewModifier {
    let on: Bool
    @State private var dark = false
    @State private var turns = 0
    #if DEBUG
    static var after = 30.0
    #else
    static let after = 30.0
    #endif
    func body(content: Content) -> some View {
        content
            .background { if on { TouchWatch { awake() } } }
            .overlay {
                if dark && on { Color.black.opacity(0.86).ignoresSafeArea().transition(.opacity).onTapGesture { awake() }.accessibilityLabel("Show the buttons").accessibilityAddTraits(.isButton) }
            }
            .onAppear { awake(on) }
            .onChange(of: on) { awake($0) }
    }
    private func awake(_ on: Bool = true) {
        turns += 1
        let now = turns
        if dark { withAnimation(.easeOut(duration: 0.25)) { dark = false } }
        guard on, !UIAccessibility.isVoiceOverRunning else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.after) { if turns == now { withAnimation(.easeInOut(duration: 1.6)) { dark = true } } }
    }
}

/// Says when a finger comes down anywhere on the screen, and takes nothing away from what's under it.
private struct TouchWatch: UIViewRepresentable {
    let touched: () -> Void
    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ v: Watcher, context: Context) { v.touched = touched }

    final class Watcher: UIView {
        var touched: () -> Void = {}
        private lazy var ear: Ear = { let e = Ear(target: nil, action: nil); e.cancelsTouchesInView = false; e.delaysTouchesEnded = false; e.told = { [weak self] in self?.touched() }; return e }()
        override func willMove(toWindow w: UIWindow?) { super.willMove(toWindow: w); ear.view?.removeGestureRecognizer(ear); w?.addGestureRecognizer(ear) }
    }
    /// Hears of every touch and gives up at once, so that nothing waits for it.
    final class Ear: UIGestureRecognizer {
        var told: () -> Void = {}
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { told(); state = .failed }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }
}

// MARK: - how it gets there

/// Only iOS itself can send the screen to a television. This says how.
struct TvHelp: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var tv = Television.shared
    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    /// Those with a Home button have Control Centre at the bottom.
    private var fromBelow: Bool {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }?.windows.first
        return UIDevice.current.userInterfaceIdiom == .phone && max(w?.safeAreaInsets.bottom ?? 0, w?.safeAreaInsets.left ?? 0) == 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Watch on your TV").font(.wide(23, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
                    Text("What you play fills the TV, and your \(device) is the remote.").font(.system(size: 15.5)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    step("switch.2", "Open Control Centre", fromBelow ? "Swipe up from the bottom edge of the screen." : "Swipe down from the top right corner of the screen.")
                    line
                    step("rectangle.on.rectangle", "Tap Screen Mirroring", "The sign with two rectangles, one over the other.")
                    line
                    step("tv", "Choose your TV", "An Apple TV, or a TV that has AirPlay. It has to be on the same Wi-Fi.")
                }
                .lacquer(20)
                Text("An adapter from \(device) to HDMI and a cable do the same.").font(.system(size: 14)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                Toggle(isOn: Binding(get: { model.settings.fillsTv }, set: { model.setFillsTv($0) })) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text("Fill the TV").font(.system(size: 16.5, weight: .medium)).foregroundColor(.white)
                        Text("When this is off, the TV shows your \(device)'s screen as it is.").font(.system(size: 13)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent).padding(.horizontal, 15).padding(.vertical, 12).lacquer(18)
            }
            .padding(.horizontal, 18).padding(.top, 30).padding(.bottom, 24)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .sheetLook([.fraction(0.74), .large])
        .onChange(of: tv.there) { if $0 { dismiss() } }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 71) }
    private func step(_ icon: String, _ title: String, _ words: String) -> some View {
        HStack(spacing: 15) {
            IconPlate(icon: icon, size: 41)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16.5, weight: .semibold)).foregroundColor(.white)
                Text(words).font(.system(size: 14)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 15).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}
