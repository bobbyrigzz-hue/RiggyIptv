import SwiftUI
import UIKit
import AVFoundation
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

/// Where the view is that VLC draws in.
struct VideoSurface: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

#if os(iOS)
/// Where our engine's picture is. There can be one place on the phone and one on a television: whoever asks last has it.
final class PictureSeat: UIView {
    func take(_ v: UIView) {
        guard v.superview !== self else { return }
        v.frame = place
        addSubview(v)
    }
    /// How it's shown: in its own shape or another.
    func shows(_ s: PictureShape, fills f: Bool) { if s != shape || f != fills { shape = s; fills = f; setNeedsLayout() } }
    private var shape = PictureShape.sent, fills = false
    private var place: CGRect { let p = shape.place(width: Double(bounds.width), height: Double(bounds.height), fills: fills); return CGRect(x: p.x, y: p.y, width: p.width, height: p.height) }
    override func layoutSubviews() {
        super.layoutSubviews()
        let p = place
        for v in subviews where v.frame != p { v.frame = p }
    }
}

/// The RiggyIPTV engine's picture; it follows the view's size by itself.
struct RiggySurface: UIViewRepresentable {
    let engine: RiggyEngine
    let pip: PipState
    var fill = false
    /// Lets what's behind show where the picture leaves room.
    var clear = false
    /// The picture is somewhere else.
    var away = false
    var shape = PictureShape.sent
    func makeUIView(context: Context) -> PictureSeat {
        pip.attachSample(engine.view.displayLayer, playback: engine.pipPlayback)
        let s = PictureSeat()
        if !away { s.take(engine.view) }
        return s
    }
    func updateUIView(_ s: PictureSeat, context: Context) {
        guard !away else { return }
        s.shows(shape, fills: fill)
        s.take(engine.view)
        let gravity: AVLayerVideoGravity = shape != .sent ? .resize : fill ? .resizeAspectFill : .resizeAspect
        if engine.view.displayLayer.videoGravity != gravity { engine.view.displayLayer.videoGravity = gravity }
        engine.view.backgroundColor = clear ? .clear : .black
    }
}

/// mpv on iPhone only reads its drawing size when a video starts, so its view never changes size:
/// it is always the screen's landscape shape, and turning the phone just scales it to fit.
struct MpvSurface: UIViewRepresentable {
    let player: MpvPlayer
    func makeUIView(context: Context) -> MpvContainer { MpvContainer(video: player.view) }
    func updateUIView(_ uiView: MpvContainer, context: Context) {}
}

final class MpvContainer: UIView {
    private let video: UIView
    init(video: UIView) {
        self.video = video
        super.init(frame: .zero)
        backgroundColor = .black
        clipsToBounds = true
        addSubview(video)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let screen = window?.screen.bounds.size ?? UIScreen.main.bounds.size
        let long = max(screen.width, screen.height), short = min(screen.width, screen.height)
        guard long > 0, bounds.width > 0, bounds.height > 0 else { return }
        video.transform = .identity
        video.bounds = CGRect(x: 0, y: 0, width: long, height: short)
        let scale = min(bounds.width / long, bounds.height / short)
        video.transform = CGAffineTransform(scaleX: scale, y: scale)
        video.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
}

/// The view Apple's player draws into; it also owns the picture-in-picture window.
struct AVSurface: UIViewRepresentable {
    let player: AVPlayer
    let pip: PipState
    var fill = false
    /// The picture is somewhere else.
    var away = false

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.backgroundColor = .black
        v.playerLayer.player = away ? nil : player
        v.playerLayer.videoGravity = .resizeAspect
        pip.attach(v.playerLayer)
        return v
    }

    func updateUIView(_ uiView: LayerView, context: Context) {
        let p = away ? nil : player
        if uiView.playerLayer.player !== p { uiView.playerLayer.player = p }
        let gravity: AVLayerVideoGravity = fill ? .resizeAspectFill : .resizeAspect
        if uiView.playerLayer.videoGravity != gravity { uiView.playerLayer.videoGravity = gravity }
    }
}
#endif

struct PlayerView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var c: PlayerController
    @State private var controlsVisible = true
    @State private var showChannels = false
    @State private var showKeypad = false
    @State private var hideTask: Task<Void, Never>?
    @FocusState private var surfaceFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    let onClose: () -> Void

    init(request: PlayerRequest, model: AppModel, onClose: @escaping () -> Void) {
        _c = StateObject(wrappedValue: PlayerController(request: request, model: model))
        self.onClose = onClose
    }

    #if os(iOS)
    private var mini: Bool { model.playerMini }
    @ObservedObject private var tv = Television.shared
    /// The picture is on a television, and this is the remote.
    private var away: Bool { tv.player === c }
    @State private var corner = UnitPoint.bottomTrailing
    @State private var drag = CGSize.zero
    /// Just changed channel with the controls away: its name shows for a moment.
    @State private var zapped = false
    @State private var zaps = 0
    /// Where the viewer is dragging the progress bar to, until they let go.
    @State private var scrub: Double?
    /// The figures of what's playing are shown.
    @State private var details = false
    /// Words and lips are being brought together.
    @State private var lips = false
    @Environment(\.verticalSizeClass) private var upright
    /// It fills the screen because the phone was turned, and goes back to its place when the phone is.
    @State private var turned = false
    /// The "Simple list" has the picture on top of every page, whatever it shows.
    private var onTop: Bool { model.settings.layout == .list }

    var body: some View {
        GeometryReader { g in
            // On the Live TV page held sideways the small player has its own place; elsewhere it sits in a corner.
            let here = g.frame(in: .global)
            let dock = mini && (c.isLive || onTop) ? model.liveDock.flatMap { $0.width > 100 && here.intersects($0) ? $0 : nil } : nil
            let w = dock?.width ?? (mini ? min(270, max(190, g.size.width * 0.5)) : g.size.width)
            let h = dock?.height ?? (mini ? w * 9 / 16 : g.size.height)
            let x = dock.map { $0.midX - here.minX } ?? (mini ? (corner.x < 0.5 ? w / 2 + 12 : g.size.width - w / 2 - 12) + drag.width : g.size.width / 2)
            let y = dock.map { $0.midY - here.minY } ?? (mini ? (corner.y < 0.5 ? h / 2 + 12 : g.size.height - h / 2 - 12) + drag.height : g.size.height / 2)
            screen
                .frame(width: w, height: h)
                .clipShape(PlayerClip(mini: mini, radius: dock.map { $0.width > g.size.width - 2 ? 0 : 15 } ?? 16))
                .overlay {
                    if mini, onTop, let dock { StageControls(c: c, channel: channel, small: dock.width < 200, stays: away, play: play, open: { setMini(false) }, close: close) }
                    else if mini { miniControls(g.size, docked: dock != nil) }
                }
                .overlay {
                    // The same fine edge as the other pictures; not where it reaches both sides of the screen.
                    if mini, dock.map({ $0.width < g.size.width - 2 }) ?? true {
                        RoundedRectangle(cornerRadius: dock == nil ? 16 : 15, style: .continuous).strokeBorder(Theme.metal, lineWidth: dock == nil ? 1 : 0.8).allowsHitTesting(false)
                    }
                }
                .shadow(color: .black.opacity(mini && dock == nil ? 0.6 : 0), radius: 18, y: 8)
                .position(x: x, y: y)
        }
        .accessibilityAddTraits(mini ? [] : .isModal)
        .modifier(TellsNowPlaying(c: c))
        .modifier(GoesToTv(c: c))
        .background {
            if !mini, !showKeypad, !model.tvHelp, c.error == nil {
                PlayerKeys(c: c, channels: { withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) { showChannels.toggle() }; if showChannels { hideControls() } },
                           shrink: { if showChannels { withAnimation(.easeOut(duration: 0.2)) { showChannels = false } } else { setMini(true) } }, shown: showControls)
            }
        }
        .modifier(Rests(on: away && !mini && c.error == nil))
        .onChange(of: away) { _ in showControls() }
        .onChange(of: scrub) { if away { tv.scrub = $0 } }
        // The buttons are all there is on the remote: they're back when what was over them is gone.
        .onChange(of: showChannels || lips) { if !$0, away { showControls() } }
        .task(id: c.current?.id) { await c.findEpisodes() }
        .sheet(isPresented: $showKeypad) {
            let near = model.liveChannelsForPanel(channel?.group)
            ClassicKeypad(find: { model.channel(numbered: $0, in: near) }) { ch in
                showKeypad = false
                let near = model.around(ch, in: model.liveChannelsForPanel(ch.group))
                c.playFromList(model.panelItems(near.list), index: near.index)
                showControls()
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { n in
            if ["stage", "film"].contains(n.object as? String) { return }
            if n.object as? String == "details" { details = true } else if n.object as? String == "lips" { c.moveSound(by: 150, everything: false); lips = true; controlsVisible = false }
            else if n.object as? String == "slow" { c.pretendStruggle(); controlsVisible = false } else { showChannels = true; controlsVisible = false }
        }
        #endif
        .onChange(of: c.current?.id) { _ in
            lips = false
            guard c.isLive, !mini, !controlsVisible, !away else { return }
            zaps += 1
            let now = zaps
            withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) { zapped = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { if zaps == now { withAnimation(.easeOut(duration: 0.25)) { zapped = false } } }
        }
        // Like any player on a phone: turned sideways the picture fills the screen, and turned back it's on top of the list again.
        .onChange(of: upright) { now in
            guard onTop, UIDevice.current.userInterfaceIdiom == .phone else { return }
            if now == .compact, mini, c.error == nil { setMini(false); turned = true } else if now == .regular, turned, !mini { setMini(true) }
        }
        // Opened again from a list rather than from the small window itself.
        .onChange(of: model.playerMini) { small in
            showChannels = false
            controlsVisible = !small
            if !small { scheduleHide() }
        }
    }

    /// The small window's own controls: tap to open it, drag it to any corner.
    private func miniControls(_ size: CGSize, docked: Bool) -> some View {
        ZStack {
            Color.black.opacity(0.001)
                .onTapGesture { setMini(false) }
                .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { if !docked { drag = $0.translation } }
                    .onEnded { v in
                        if docked {
                            // A flick across the picture goes to the next or the previous channel.
                            let dx = v.translation.width
                            if c.isLive, c.items.count > 1, abs(dx) > 50, abs(dx) > abs(v.translation.height) * 1.5 { Knock.chosen(); if dx < 0 { c.next() } else { c.previous() } }
                            return
                        }
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            corner = UnitPoint(x: v.predictedEndLocation.x < size.width / 2 ? 0 : 1, y: v.predictedEndLocation.y < size.height / 2 ? 0 : 1)
                            drag = .zero
                        }
                    })
                .accessibilityLabel("Open player")
                .accessibilityAddTraits(.isButton)
            VStack {
                HStack {
                    miniButton("arrow.up.left.and.arrow.down.right", "Open player") { setMini(false) }
                    Spacer()
                    if docked && (c.usingAV || (c.usingAlt && c.altKind == .riggy)) && c.pip.possible {
                        miniButton("pip.enter", "Picture in picture") { c.pip.start() }
                    }
                    miniButton("xmark", "Stop and close") { close() }
                }
                Spacer()
                HStack {
                    miniButton(c.playing || c.buffering ? "pause.fill" : "play.fill", c.playing ? "Pause" : "Play") { c.togglePause() }
                    Spacer()
                    if c.isLive && c.items.count > 1 { miniButton("chevron.down", "Next channel") { c.next() } }
                }
            }
            .padding(6)
        }
    }

    private func miniButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12.5, weight: .bold)).foregroundColor(.white)
                .frame(width: 32, height: 32).background(Circle().fill(Color.black.opacity(0.52))).overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.7))
                .padding(3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func setMini(_ on: Bool) {
        turned = false
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            model.playerMini = on
            showChannels = false
            controlsVisible = !on
        }
        if !on { scheduleHide() }
    }
    /// What's wrong is written over the picture there.
    private var onStage: Bool { onTop && (model.liveDock?.width ?? 0) > 200 }
    #else
    var body: some View { screen }
    private let mini = false
    private let onStage = false
    #endif

    private var screen: some View {
        // Small, it's as large as its place is, also where that touches the edge of the screen.
        let out: Edge.Set = mini ? [] : .all
        return ZStack {
            Color.black.ignoresSafeArea(edges: out)
            #if os(iOS)
            VolumeHost().frame(width: 1, height: 1).allowsHitTesting(false)
            // (The surface of Apple's player stays in place, so that picture in picture stays ready.)
            if let v = c.vlcView {
                GeometryReader { g in
                    VideoSurface(view: v)
                        .frame(width: g.size.width, height: g.size.height)
                        .scaleEffect(vlcFillScale(g.size))
                }
                .ignoresSafeArea(edges: out)
                .clipped()
            }
            AVSurface(player: c.av, pip: c.pip, fill: c.fill, away: away).ignoresSafeArea(edges: out).opacity(c.usingAV && !away ? 1 : 0).allowsHitTesting(false)
            if c.usingAlt {
                if c.altKind == .riggy {
                    if !mini && !c.fill && !away && c.shape != .screen && model.settings.roomLight {
                        GeometryReader { g in
                            // An upright phone leaves room above and below the picture: that's lit by it.
                            let v = c.videoSize, w = g.size.width, h = v.width > 0 ? w * v.height / v.width : w * 9 / 16
                            if h < g.size.height * 0.72 { RoomLight(reach: 230, large: true).frame(width: w + 460, height: h + 460).position(x: w / 2, y: g.size.height / 2) }
                        }
                        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                    }
                    RiggySurface(engine: c.riggy, pip: c.pip, fill: c.fill && !mini, clear: !mini, away: away, shape: c.shape).ignoresSafeArea(edges: out).allowsHitTesting(false)
                } else {
                    MpvSurface(player: c.mpv).ignoresSafeArea(edges: out).allowsHitTesting(false)
                }
            }
            // Until a film's first picture is there, its poster lights the room.
            if away { OnTheTv(c: c, channel: channel, mini: mini, buttons: mini && onTop).ignoresSafeArea(edges: out).allowsHitTesting(false).transition(.opacity) }
            else if !mini, !c.isLive, c.buffering, c.videoSize == .zero, c.error == nil, let art = c.current?.image, !art.isBlank {
                SoftPicture(url: art).opacity(0.55)
                    .overlay(RadialGradient(colors: [.clear, .black.opacity(0.75)], center: .center, startRadius: 60, endRadius: 520))
                    .ignoresSafeArea().transition(.opacity)
            }
            #else
            if let v = c.vlcView { VideoSurface(view: v).ignoresSafeArea() }
            #endif

            #if os(tvOS)
            // Invisible full-screen button that receives remote presses while the controls are hidden.
            Button(action: { showControls() }) { Color.clear }
                .buttonStyle(InvisibleButtonStyle())
                .focused($surfaceFocused)
                .disabled(controlsVisible && c.error == nil)
                .onMoveCommand(perform: handleMove)
                .onPlayPauseCommand { c.togglePause(); showControls() }
            #else
            if !mini {
                PlayerGestureLayer(c: c) { controlsVisible && !away ? hideControls() : showControls() }
                    .ignoresSafeArea()
            }
            if !away { subtitles }
            #endif

            if c.buffering && c.error == nil {
                #if os(iOS)
                // It turns in the very middle, between the buttons, and what's said about it stands below them.
                Spinner(size: mini ? 30 : 54).frame(width: mini ? 30 : 54, height: mini ? 30 : 54)
                    .overlay(alignment: .top) { if !mini { waitingFor.fixedSize().offset(y: 74) } }
                    .allowsHitTesting(false)
                #else
                VStack(spacing: 14) {
                    ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(2)
                    if !mini, c.reconnecting || c.providerBusy {
                        Text(c.providerBusy ? "Waiting for your provider…" : "Reconnecting…").font(Theme.small.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.6)))
                    }
                }
                .allowsHitTesting(false)
                #endif
            }

            if let err = c.error {
                if mini { if !onStage { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 26)).foregroundColor(Theme.amber) } } else { errorPanel(err) }
            } else if controlsVisible && !mini {
                #if os(iOS)
                phoneControls.transition(.opacity)
                #else
                controls.transition(.opacity)
                #endif
            }

            if let s = c.upNextSeconds, c.error == nil, !mini { upNextCard(s) }

            #if os(iOS)
            if let s = c.struggle, let v = c.lighter, c.error == nil, !mini, !showChannels, !lips { lighterCard(v, s.words).transition(.opacity) }
            if zapped, c.isLive, !mini, !controlsVisible, !showChannels, !lips, c.error == nil {
                ClassicInfoBar(channel: channel, title: c.current?.title ?? "", wide: false)
                    .frame(maxWidth: 560).padding(.horizontal, 16).padding(.bottom, 18)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if details, !mini, c.error == nil, !showChannels { figures.transition(.opacity) }
            if lips, !mini, c.error == nil, !showChannels, !controlsVisible {
                LipsCard(c: c) { withAnimation(.easeOut(duration: 0.2)) { lips = false } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if showChannels {
                ChannelPanel(c: c) { withAnimation(.easeOut(duration: 0.2)) { showChannels = false } }
                    .transition(.move(edge: .leading))
            }
            #endif

            if let n = c.notice, !mini {
                VStack {
                    #if os(iOS)
                    // (On the remote the channel's sign is there.)
                    if away { Spacer(minLength: 0); Spacer(minLength: 0) }
                    Text(n).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).multilineTextAlignment(.center)
                        .padding(.horizontal, 20).padding(.vertical, 11).glass(RoundedRectangle(cornerRadius: 21, style: .continuous))
                        .padding(.horizontal, 24).padding(.top, 72)
                    #else
                    Text(n).font(Theme.body).foregroundColor(.white)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.7)))
                        .padding(.top, 60)
                    #endif
                    Spacer()
                }
                .task(id: n) {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    c.notice = nil
                }
            }
        }
        .onAppear {
            setIdleTimer(disabled: true)
            #if os(iOS)
            // The keyboard would stay in front of the picture (opening something from Search).
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            #endif
            c.onSleep = { close() }
            #if os(iOS)
            // Back to where it was opened from.
            c.onFinished = { close() }
            #endif
            c.start()
            scheduleHide()
        }
        .onDisappear {
            c.stop()
            // (These hold on to this page, and with it to the player itself: neither would ever go away.)
            c.onSleep = nil
            #if os(iOS)
            c.onFinished = nil
            #endif
            setIdleTimer(disabled: false)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { c.enteredBackground() }
            if phase == .active { c.enteredForeground() }
        }
        #if os(tvOS)
        .onExitCommand {
            if controlsVisible && c.error == nil { hideControls() } else { close() }
        }
        #endif
        .preferredColorScheme(.dark)
        #if os(iOS)
        .task(id: "\(c.current?.id ?? "") \(c.videoSize == .zero) \(c.error == nil)") { await c.findVersions() }
        .statusBarHidden(!mini)
        .persistentSystemOverlays(controlsVisible || mini ? .automatic : .hidden)
        #endif
    }

    // MARK: controls (iPhone and iPad)

    #if os(iOS)
    private var figures: some View {
        GeometryReader { g in
            // Held sideways there's no room for it beside the buttons.
            if g.size.height > 560 || !controlsVisible {
                DetailsCard(c: c) { withAnimation(.easeOut(duration: 0.2)) { details = false } }
                    .padding(.leading, 16).padding(.top, controlsVisible ? 66 : 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var channel: Channel? { c.isLive ? c.current.flatMap { model.channel(for: $0.ref) } : nil }

    private var phoneControls: some View {
        GeometryReader { g in
            let wide = g.size.width > 600
            let box = c.isLive && model.settings.layout == .classic
            ZStack {
                // Only the top and bottom are darkened: the picture itself stays as it is.
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.72), .black.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom).frame(height: wide ? 120 : 190)
                    Spacer(minLength: 0)
                    LinearGradient(colors: [.clear, .black.opacity(0.45), .black.opacity(0.88)], startPoint: .top, endPoint: .bottom).frame(height: wide ? 210 : 330)
                }
                .ignoresSafeArea().allowsHitTesting(false)

                VStack(spacing: 0) {
                    topRow(wide: wide, box: box)
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 13) {
                        if !wide && !box {
                            HStack(spacing: 12) {
                                titleBlock(big: true).frame(maxWidth: .infinity, alignment: .leading)
                                if let channel { heart(channel, iconOnly: true) }
                            }
                        }
                        if box { ClassicInfoBar(channel: channel, title: c.current?.title ?? "", wide: wide) }
                        else if c.isLive { liveBar }
                        else if c.canSeek {
                            // The film jumps when you let go, not at every step while dragging.
                            Scrubber(position: c.positionMs, length: c.durationMs, scrub: $scrub) { hideTask?.cancel() } ended: { s in c.seek(toFraction: s); scrub = nil; scheduleHide() }
                        }
                        actionRow(roomy: wide, saves: wide || box)
                    }
                    .padding(.horizontal, 20).padding(.bottom, wide ? 6 : 18)
                }

                HStack(spacing: wide ? 34 : 18) {
                    if c.items.count > 1 {
                        control(c.isLive ? "chevron.up" : "backward.end.fill", c.isLive ? "Previous channel" : "Previous", 50) { c.previous(); showControls() }
                    }
                    if c.canSeek { control("gobackward.\(c.skipBack)", "Back \(c.skipBack) seconds", 54) { c.seek(bySeconds: -c.skipBack); showControls() } }
                    control(c.playing ? "pause.fill" : "play.fill", c.playing ? "Pause" : "Play", 78) { c.togglePause(); showControls() }
                        .opacity(c.buffering ? 0 : 1)
                    if c.canSeek { control("goforward.\(c.skipForward)", "Forward \(c.skipForward) seconds", 54) { c.seek(bySeconds: c.skipForward); showControls() } }
                    if c.items.count > 1 {
                        control(c.isLive ? "chevron.down" : "forward.end.fill", c.isLive ? "Next channel" : "Next", 50) { c.next(); showControls() }
                    }
                }
                .opacity(scrub == nil ? 1 : 0)
                // On a phone held sideways the information bar is tall: the buttons stand in the room above it.
                .offset(y: box && wide && g.size.height < 560 ? -72 : 0)
            }
        }
    }

    /// Why it isn't playing at the moment, when it takes a while.
    @ViewBuilder private var waitingFor: some View {
        if c.reconnecting || c.providerBusy {
            Text(c.providerBusy ? "Waiting for your provider…" : "Reconnecting…").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                .padding(.horizontal, 17).frame(height: 38).glass(Capsule())
        } else if let slow = c.tooSlow, c.lighter == nil {
            VStack(spacing: 3) {
                Text("Coming in too slowly").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                Text(slow).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.muted)
            }
            .padding(.horizontal, 20).padding(.vertical, 11).glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private func control(_ icon: String, _ label: String, _ size: CGFloat, action: @escaping () -> Void) -> some View { RoundGlass(icon: icon, label: label, size: size, action: action) }

    private func topRow(wide: Bool, box: Bool) -> some View {
        HStack(spacing: 11) {
            RoundGlass(icon: "chevron.down", label: "Shrink the player", size: 44) { setMini(true) }
            if wide && !box { titleBlock(big: false) }
            Spacer(minLength: 4)
            if let s = c.sleepAt {
                HStack(spacing: 6) { Image(systemName: "moon.fill").font(.system(size: 12)); Text(Fmt.clock(Int(s.timeIntervalSince1970 * 1000), use24h: model.settings.use24h)).font(.system(size: 14, weight: .semibold)).monospacedDigit() }
                    .foregroundColor(.white).padding(.horizontal, 14).frame(height: 44).glass(Capsule())
                    .accessibilityElement(children: .combine).accessibilityLabel("Stops at \(Fmt.clock(Int(s.timeIntervalSince1970 * 1000), use24h: model.settings.use24h))")
            }
            HStack(spacing: 0) {
                // What Apple's player can't play gets there with the whole screen.
                if away {} else if c.usingAV { AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("AirPlay") } else {
                    Button { Knock.light(); if c.fitsAirPlay { c.forAirPlay() } else { hideTask?.cancel(); model.tvHelp = true } } label: { topIcon("airplayvideo") }.buttonStyle(.plain).accessibilityLabel(c.fitsAirPlay ? "AirPlay" : "Watch on your TV")
                }
                if (c.usingAV || (c.usingAlt && c.altKind == .riggy)) && c.pip.possible {
                    Button { Knock.light(); c.pip.start() } label: { topIcon("pip.enter") }.buttonStyle(.plain).accessibilityLabel("Picture in picture")
                }
                tracksMenu
                moreMenu
            }
            .padding(.horizontal, 3)
            .glass(Capsule())
            RoundGlass(icon: "xmark", label: "Close", size: 44) { close() }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private func topIcon(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundColor(.white).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func titleBlock(big: Bool) -> some View {
        let ch = channel, now = ch.flatMap { model.nowNext($0).0 }
        let name = ch.map { Tidy.channel($0.name).title } ?? Tidy.film(c.current?.title ?? "").title
        let sub = c.isLive ? (now == nil ? "" : name) : c.current?.subtitle ?? ""
        return HStack(spacing: 13) {
            // (On the remote it's there already, larger.)
            if let ch, !(away && big) { LogoPlate(url: ch.logo, name: ch.name, size: big ? 52 : 44) }
            VStack(alignment: .leading, spacing: 3) {
                Text(now?.title ?? name).font(.wide(big ? 19 : 16.5, .bold)).foregroundColor(.white).lineLimit(big ? 2 : 1).minimumScaleFactor(0.8)
                HStack(spacing: 7) {
                    if !sub.isBlank { Text(sub).font(.system(size: 14)).foregroundColor(Theme.muted).lineLimit(1) }
                    let t = pictureTag(c.videoSize)
                    if !t.isEmpty { Tag(text: t, strong: true) }
                }
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 6)
    }

    /// Live: how far through the programme we are, and what's next.
    @ViewBuilder private var liveBar: some View {
        if let ch = channel {
            let (now, next) = model.nowNext(ch)
            if let now { ProgrammeMeter(programme: now, bright: true) }
            if let next { Text("Next at \(Fmt.clock(next.start, use24h: model.settings.use24h)): \(next.title)").font(.system(size: 14)).foregroundColor(Theme.muted).lineLimit(1) }
        }
    }

    private func heart(_ ch: Channel, iconOnly: Bool) -> some View {
        let saved = model.isFavourite(ch.ref)
        return GlassPill(icon: saved ? "heart.fill" : "heart", title: saved ? "Saved" : "Favourite", on: saved, iconOnly: iconOnly) { model.toggleFavourite(ch); showControls() }
    }

    /// `saves`: the heart is in this row, and not beside the title.
    @ViewBuilder private func actionRow(roomy: Bool, saves: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            actions(roomy: roomy, saves: saves, words: true)
            actions(roomy: roomy, saves: saves, words: false)
            // Up to the edge of the screen, so nothing is cut off before it.
            ScrollView(.horizontal, showsIndicators: false) { actions(roomy: roomy, saves: saves, words: true).padding(.horizontal, 20) }.padding(.horizontal, -20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `words`: there's room for all of them.
    private func actions(roomy: Bool, saves: Bool, words: Bool) -> some View {
        HStack(spacing: words ? 10 : 8) {
            if c.behindLive { GlassPill(icon: "dot.radiowaves.left.and.right", title: "Go live", primary: true) { c.goLive(); showControls() } }
            if c.isLive {
                GlassPill(icon: "list.bullet", title: "Channels", primary: !c.behindLive) { withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) { showChannels = true }; hideControls() }
                if model.lastChannel != nil {
                    GlassPill(icon: "arrow.uturn.backward", title: "Last channel", iconOnly: !roomy) { if let s = model.lastSeat() { c.playFromList(s.items, index: s.index) }; showControls() }
                }
                if model.settings.layout == .classic { GlassPill(icon: "circle.grid.3x3.fill", title: "Number") { showKeypad = true } }
                if c.versions.count > 1 { versionsMenu }
                if c.canStartOver { GlassPill(icon: "arrow.counterclockwise", title: "Start over", iconOnly: !words) { c.startOver(); showControls() } }
            }
            if saves, let channel { heart(channel, iconOnly: !roomy) }
        }
        .padding(.vertical, 2)
    }

    /// The same channel in 4K, in Full HD, in HD: a tap away.
    private var versionsMenu: some View {
        let now = pictureTag(c.videoSize).ifBlank("Quality")
        return Menu {
            Section("This channel in") {
                ForEach(c.versions) { v in Button { play(v) } label: { checkLabel(v.called, v.id == c.current?.id) } }
            }
        } label: {
            HStack(spacing: 7) {
                Text(now).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.muted)
            }
            .lineLimit(1).fixedSize().padding(.horizontal, 17).frame(height: 44).contentShape(Capsule())
        }
        .glass(Capsule())
        .accessibilityLabel("Picture quality, now \(now)")
        .simultaneousGesture(TapGesture().onEnded { hideTask?.cancel() })
    }
    private func play(_ v: ChannelVersion) {
        Knock.chosen()
        if let i = model.panelItems([v.channel]).first { c.playInstead(i) }
        if !mini { showControls() }
    }

    /// The line can't carry this picture, and the provider has the channel with a lighter one.
    private func lighterCard(_ v: ChannelVersion, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("This channel comes in too slowly").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                Text(words).font(.system(size: 13.5)).monospacedDigit().foregroundColor(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                Button(v.picture.isEmpty ? "Watch a lighter one" : "Watch in \(v.picture)") { play(v) }.buttonStyle(PillButtonStyle(primary: true))
                Button("Not now") { Knock.light(); withAnimation(.easeOut(duration: 0.2)) { c.putUp() } }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(16)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous), tint: Theme.hex(0x0E0B0C, 0.7))
        .frame(maxWidth: 400, alignment: .trailing)
        .padding(.horizontal, 18).padding(.bottom, controlsVisible ? 190 : 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .accessibilityElement(children: .contain)
    }

    /// Subtitles from the RiggyIPTV engine (the other players draw their own).
    @ViewBuilder private var subtitles: some View {
        if c.usingAlt && c.altKind == .riggy && c.currentSubtitle >= 0 && c.error == nil {
            GeometryReader { g in
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                    let text = c.riggy.subtitleText
                    VStack {
                        Spacer(minLength: 0)
                        if !text.isEmpty {
                            Words(text: text, size: Words.size(in: g.size, mini: mini) * model.settings.words.times, boxed: model.settings.wordsBoxed)
                                .padding(.horizontal, mini ? 8 : 20)
                                .padding(.bottom, mini ? 6 : controlsVisible ? 150 : 26)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .allowsHitTesting(false)
        }
    }
    #else
    // MARK: controls

    private var controls: some View {
        // Top and bottom bars run edge to edge behind a soft gradient; their contents stay inside the
        // safe area, so nothing sits under the Dynamic Island or the rounded corners on its side.
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.current?.title ?? "").font(Theme.title).foregroundColor(.white).lineLimit(1)
                    if let sub = c.current?.subtitle, !sub.isEmpty {
                        Text(sub).font(Theme.small).foregroundColor(Theme.muted).lineLimit(1)
                    }
                    if c.isLive, let ref = c.current?.ref, let ch = model.channel(for: ref) {
                        let (now, next) = model.nowNext(ch)
                        if let now { Text("Now: \(now.title)").font(Theme.small).foregroundColor(Theme.muted).lineLimit(1) }
                        if let next { Text("Next \(Fmt.clock(next.start, use24h: model.settings.use24h)): \(next.title)").font(Theme.small).foregroundColor(Theme.dim).lineLimit(1) }
                    }
                }
                Spacer(minLength: 12)
            }
            .padding(.horizontal, Theme.tv ? 60 : 20)
            .padding(.top, Theme.tv ? 50 : 12)
            .padding(.bottom, Theme.tv ? 40 : 28)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [Color.black.opacity(0.8), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())

            Spacer(minLength: 0)

            VStack(spacing: Theme.tv ? 18 : 10) {
                if c.canSeek {
                    HStack(spacing: 12) {
                        Text(Fmt.duration(c.positionMs)).monospacedDigit()
                        ProgressView(value: c.durationMs > 0 ? Double(c.positionMs) / Double(c.durationMs) : 0).tint(Theme.accentBright)
                        Text("-" + Fmt.duration(max(0, c.durationMs - c.positionMs))).monospacedDigit()
                    }
                    .font(Theme.small.weight(.semibold)).foregroundColor(.white)
                }
                HStack(spacing: Theme.tv ? 34 : 26) {
                    if c.items.count > 1 {
                        controlButton(c.isLive ? "chevron.up" : "backward.end.fill", c.isLive ? "Previous channel" : "Previous") { c.previous(); showControls() }
                    }
                    if c.canSeek {
                        controlButton("gobackward.10", "Back 10 seconds") { c.seek(bySeconds: -10); showControls() }
                    }
                    controlButton(c.playing ? "pause.fill" : "play.fill", c.playing ? "Pause" : "Play", big: true) { c.togglePause(); showControls() }
                    if c.canSeek {
                        controlButton("goforward.30", "Forward 30 seconds") { c.seek(bySeconds: 30); showControls() }
                    }
                    if c.items.count > 1 {
                        controlButton(c.isLive ? "chevron.down" : "forward.end.fill", c.isLive ? "Next channel" : "Next") { c.next(); showControls() }
                    }
                    if c.isLive, let ref = c.current?.ref, let ch = model.channel(for: ref) {
                        controlButton(model.isFavourite(ch.ref) ? "heart.fill" : "heart", "Favourite") { model.toggleFavourite(ch); showControls() }
                    }
                }
                if c.behindLive || (c.isLive && c.canStartOver) {
                    HStack(spacing: 12) {
                        if c.isLive && c.canStartOver {
                            Button { c.startOver(); showControls() } label: {
                                Label("Start over", systemImage: "arrow.uturn.backward")
                            }
                            .buttonStyle(PillButtonStyle())
                        }
                        if c.behindLive {
                            Button { c.goLive(); showControls() } label: {
                                Label("Go live", systemImage: "dot.radiowaves.left.and.right")
                            }
                            .buttonStyle(PillButtonStyle(primary: true))
                        }
                    }
                }
                #if os(tvOS)
                Text(c.isLive ? "Up / Down: change channel   ·   Back: hide controls" : "Left / Right: skip   ·   Back: hide controls")
                    .font(Theme.small).foregroundColor(Theme.dim)
                #endif
            }
            .padding(.horizontal, Theme.tv ? 60 : 24)
            .padding(.top, Theme.tv ? 40 : 30)
            .padding(.bottom, Theme.tv ? 50 : 10)
            .frame(maxWidth: Theme.tv ? .infinity : 760)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [.clear, Color.black.opacity(0.8)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        }
    }
    #endif

    // MARK: menus (iPhone and iPad)

    #if os(iOS)
    private func checkLabel(_ text: String, _ on: Bool) -> some View {
        Group { if on { Label(text, systemImage: "checkmark") } else { Text(text) } }
    }

    private var tracksMenu: some View {
        Menu {
            Section("Audio") {
                if c.audioTracks.isEmpty {
                    Text("Only one audio track")
                } else {
                    ForEach(c.audioTracks) { t in
                        Button { c.selectAudio(t.id) } label: { checkLabel(t.name, t.id == c.currentAudio) }
                    }
                }
            }
            Section("Subtitles") {
                Button { c.selectSubtitle(-1) } label: { checkLabel("Off", c.currentSubtitle < 0) }
                ForEach(c.subtitleTracks) { t in
                    Button { c.selectSubtitle(t.id) } label: { checkLabel(t.name, t.id == c.currentSubtitle) }
                }
                if c.subtitleTracks.isEmpty { Text("None in this stream") }
            }
            if c.canEven {
                Section("Volume") {
                    Button { c.setEven(!model.settings.evenSound) } label: { checkLabel("Even out loud and quiet", model.settings.evenSound) }
                }
                if c.videoSize != .zero {
                    Button { withAnimation(.easeOut(duration: 0.25)) { lips = true }; hideControls() } label: {
                        Label(c.soundLater == 0 ? "Lip sync" : "Lip sync: \(AppSettings.lipsText(c.soundLater))", systemImage: "arrow.left.and.right")
                    }
                }
            }
        } label: {
            topIcon("captions.bubble")
        }
        .accessibilityLabel("Audio and subtitles")
        .simultaneousGesture(TapGesture().onEnded { hideTask?.cancel() })
    }

    private var moreMenu: some View {
        Menu {
            Button { c.fill.toggle() } label: {
                Label(c.fill ? "Show whole picture" : "Fill the screen",
                      systemImage: c.fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            if c.usingAlt && c.altKind == .riggy {
                // For channels that come in the wrong shape. It's kept for this one.
                Menu {
                    ForEach(PictureShape.allCases, id: \.self) { s in Button { c.setShape(s) } label: { checkLabel(s.label, s == c.shape) } }
                } label: { Label(c.shape == .sent ? "Picture shape" : "Picture shape: \(c.shape.label)", systemImage: "aspectratio") }
            }
            if c.canSeek {
                Menu {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { r in
                        Button { c.setRate(r) } label: { checkLabel(r == 1 ? "Normal" : "\(r.formatted())×", r == c.rate) }
                    }
                } label: { Label("Speed", systemImage: "speedometer") }
            }
            Menu {
                Button { c.setSleep(at: nil) } label: { checkLabel("Off", c.sleepAt == nil) }
                ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                    Button("\(m) minutes") { c.setSleep(at: Date().addingTimeInterval(Double(m) * 60)) }
                }
                if c.isLive, let ref = c.current?.ref, let ch = model.channel(for: ref), let now = model.nowNext(ch).0 {
                    Button("When “\(now.title)” ends") { c.setSleep(at: Date(timeIntervalSince1970: Double(now.stop) / 1000)) }
                }
                if c.current?.ref.kind == .movie || c.current?.ref.kind == .episode, c.durationMs > 0 {
                    Button("At the end of this") {
                        c.setSleep(at: Date().addingTimeInterval(Double(max(0, c.durationMs - c.positionMs)) / 1000 / Double(c.rate)))
                    }
                }
            } label: { Label("Sleep timer", systemImage: "moon.zzz") }
            Button { withAnimation(.easeOut(duration: 0.2)) { details.toggle() }; if details { hideControls() } } label: { Label(details ? "Hide details" : "Details", systemImage: "info.circle") }
        } label: {
            topIcon("ellipsis")
        }
        .accessibilityLabel("More options")
        .simultaneousGesture(TapGesture().onEnded { hideTask?.cancel() })
    }
    #endif

    #if os(iOS)
    /// The next episode, and a ring that runs out before it starts.
    private func upNextCard(_ seconds: Int) -> some View {
        let next = c.items.indices.contains(c.index + 1) ? c.items[c.index + 1] : nil
        return HStack(spacing: 15) {
            RemoteImage(url: next?.image ?? "", placeholder: "play.rectangle").frame(width: 104, height: 70).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    ZStack {
                        Circle().fill(.black.opacity(0.5))
                        Circle().stroke(.white.opacity(0.3), lineWidth: 3).padding(2)
                        Circle().trim(from: 0, to: min(1, Double(seconds) / 10)).stroke(Theme.hex(0xFF5A60), style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)).padding(2)
                            .animation(.linear(duration: 1), value: seconds)
                        Text("\(seconds)").font(.wide(14, .bold)).monospacedDigit().foregroundColor(.white)
                    }
                    .frame(width: 42, height: 42)
                }
            VStack(alignment: .leading, spacing: 9) {
                Text(next?.title ?? "Next episode").font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                HStack(spacing: 9) {
                    Button("Play now") { c.next() }.buttonStyle(PillButtonStyle(primary: true))
                    Button("Not now") { c.cancelUpNext() }.buttonStyle(PillButtonStyle())
                }
            }
        }
        .padding(13)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous), tint: Theme.hex(0x0E0B0C, 0.7))
        .frame(maxWidth: 400)
        .padding(.horizontal, 18).padding(.bottom, controlsVisible ? 150 : 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .accessibilityElement(children: .contain).accessibilityLabel("Next episode in \(seconds) seconds")
    }
    #else
    private func upNextCard(_ seconds: Int) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Next episode in \(seconds)").font(Theme.bodyBold).foregroundColor(.white)
                    if c.items.indices.contains(c.index + 1) {
                        Text(c.items[c.index + 1].title).font(Theme.small).foregroundColor(Theme.muted).lineLimit(1)
                    }
                    HStack(spacing: 10) {
                        Button("Play now") { c.next() }.buttonStyle(PillButtonStyle(primary: true))
                        Button("Cancel") { c.cancelUpNext() }.buttonStyle(PillButtonStyle())
                    }
                }
                .padding(16)
                .frame(maxWidth: 320, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(.ultraThinMaterial))
                .padding(.trailing, 24)
                .padding(.bottom, controlsVisible ? 150 : 40)
            }
        }
    }
    #endif

    /// How much to enlarge VLC's picture so it fills the screen (VLC fits it by default).
    private func vlcFillScale(_ s: CGSize) -> CGFloat {
        let v = c.videoSize
        guard c.fill, !c.usingAV, v.width > 0, v.height > 0, s.width > 0, s.height > 0 else { return 1 }
        let fit = min(s.width / v.width, s.height / v.height)
        let fw = v.width * fit, fh = v.height * fit
        return max(s.width / fw, s.height / fh)
    }

    private func controlButton(_ icon: String, _ label: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        let size: CGFloat = Theme.tv ? (big ? 110 : 90) : (big ? 64 : 46)
        return Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: Theme.tv ? (big ? 44 : 34) : (big ? 28 : 19), weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(RoundIconButtonStyle())
        .accessibilityLabel(label)
    }

    #if os(iOS)
    private func errorPanel(_ text: String) -> some View {
        let live = c.isLive, said = c.failure(text)
        return VStack(spacing: 15) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 21, weight: .semibold)).foregroundColor(Theme.amber)
                .frame(width: 50, height: 50).background(Circle().fill(Theme.amber.opacity(0.13)))
            VStack(spacing: 7) {
                Text(said.title).font(.wide(18.5, .bold)).foregroundColor(.white).lineLimit(3).minimumScaleFactor(0.8)
                Text(said.why).font(.system(size: 15.5)).foregroundColor(Theme.muted).lineSpacing(2)
                if !c.errorDetail.isEmpty { Text(c.errorDetail).font(.system(size: 11.5)).foregroundColor(Theme.dim).padding(.top, 2) }
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { errorButtons(live) }
                // On an upright phone: the one people want across the panel, the others side by side under it.
                VStack(spacing: 10) {
                    Button { c.retry() } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(PillButtonStyle(primary: true))
                    HStack(spacing: 10) {
                        if c.items.count > 1 { Button { c.next() } label: { Text(live ? "Next channel" : "Next").lineLimit(1).frame(maxWidth: .infinity) }.buttonStyle(PillButtonStyle()) }
                        Button { close() } label: { Text("Close").frame(maxWidth: .infinity) }.buttonStyle(PillButtonStyle())
                    }
                }
            }
            if let v = c.instead {
                Button { play(v) } label: {
                    Label(v.picture.isEmpty ? "Try the channel's other version" : "Try it in \(v.picture)", systemImage: "rectangle.on.rectangle").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.accentBright).frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button { close(); model.checking = true } label: {
                Label("Find out why", systemImage: "speedometer").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.accentBright).frame(minHeight: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Checks your internet, your provider and your subscription")
            if model.playlists.count > 1 {
                Menu {
                    ForEach(model.playlists.filter { $0.id != model.activePlaylist?.id }) { p in
                        Button(p.name) { close(); model.selectPlaylist(p) }
                    }
                } label: {
                    Label("Switch to another playlist", systemImage: "arrow.triangle.2.circlepath").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.accentBright).frame(minHeight: 40)
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 22)
        .frame(maxWidth: 460)
        .glass(RoundedRectangle(cornerRadius: 28, style: .continuous), tint: Theme.hex(0x0E0B0C, 0.72))
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func errorButtons(_ live: Bool) -> some View {
        Button("Try again") { c.retry() }.buttonStyle(PillButtonStyle(primary: true))
        if c.items.count > 1 { Button(live ? "Next channel" : "Next") { c.next() }.buttonStyle(PillButtonStyle()) }
        Button("Close") { close() }.buttonStyle(PillButtonStyle())
    }
    #else
    private func errorPanel(_ text: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: Theme.tv ? 60 : 30)).foregroundColor(Theme.amber)
            Text(text).font(Theme.tv ? Theme.body : .system(size: 16.5, weight: .medium)).foregroundColor(.white).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: Theme.tv ? 700 : 460)
            if !c.errorDetail.isEmpty {
                Text(c.errorDetail).font(.system(size: 12)).foregroundColor(Theme.dim).multilineTextAlignment(.center).frame(maxWidth: 700)
            }
            HStack(spacing: 20) {
                Button("Try again") { c.retry() }.buttonStyle(PillButtonStyle(primary: true))
                if c.items.count > 1 { Button(c.isLive ? "Next channel" : "Next") { c.next() }.buttonStyle(PillButtonStyle()) }
                Button("Close") { close() }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(Theme.tv ? 40 : 26)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.panel.opacity(0.95)))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.9))
        .padding()
    }
    #endif

    // MARK: behaviour

    #if os(tvOS)
    private func handleMove(_ d: MoveCommandDirection) {
        switch d {
        case .up: if c.isLive { c.previous() } else { showControls() }
        case .down: if c.isLive { c.next() } else { showControls() }
        case .left: if c.canSeek { c.seek(bySeconds: -10) }; showControls()
        case .right: if c.canSeek { c.seek(bySeconds: 30) }; showControls()
        @unknown default: break
        }
    }
    #endif

    private func showControls() {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        scheduleHide()
    }

    private func hideControls() {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = false }
        #if os(tvOS)
        surfaceFocused = true
        #endif
    }

    private func scheduleHide() {
        hideTask?.cancel()
        #if DEBUG
        if DemoMode.active { return }   // keep the controls on screen for the App Store pictures
        #endif
        #if os(iOS)
        if away { return }
        #endif
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled && c.error == nil && c.playing { hideControls() }
        }
    }

    private func close() {
        #if os(iOS)
        let l = RiggyEngine.lately(); model.watchedLast = (l.minutes, l.stops, c.error != nil)
        #endif
        c.stop()
        onClose()
    }

    private func setIdleTimer(disabled: Bool) {
        UIApplication.shared.isIdleTimerDisabled = disabled
    }
}

#if os(iOS)
/// Rounded corners for the small window; full screen isn't cut at all, so the picture can run under the
/// rounded screen corners. One shape for both keeps the video view in place while it changes size.
struct PlayerClip: Shape {
    let mini: Bool
    /// Square where the picture goes from edge to edge.
    var radius: CGFloat = 16
    func path(in r: CGRect) -> Path {
        mini ? Path(roundedRect: r, cornerRadius: radius, style: .continuous) : Path(r.insetBy(dx: -600, dy: -600))
    }
}
#endif
