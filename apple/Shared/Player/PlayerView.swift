import SwiftUI
import UIKit
import AVFoundation
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

/// The UIView VLC draws video into.
struct VideoSurface: UIViewRepresentable {
    let player: VLCMediaPlayer

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        player.drawable = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

#if os(iOS)
/// The RiggyIPTV engine's picture; it follows the view's size by itself.
struct RiggySurface: UIViewRepresentable {
    let engine: RiggyEngine
    let pip: PipState
    var fill = false
    func makeUIView(context: Context) -> UIView {
        pip.attachSample(engine.view.displayLayer, playback: engine.pipPlayback)
        return engine.view
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        let gravity: AVLayerVideoGravity = fill ? .resizeAspectFill : .resizeAspect
        if engine.view.displayLayer.videoGravity != gravity { engine.view.displayLayer.videoGravity = gravity }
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

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        pip.attach(v.playerLayer)
        return v
    }

    func updateUIView(_ uiView: LayerView, context: Context) {
        if uiView.playerLayer.player !== player { uiView.playerLayer.player = player }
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
    @State private var corner = UnitPoint.bottomTrailing
    @State private var drag = CGSize.zero
    /// Where the viewer is dragging the progress bar to, until they let go.
    @State private var scrub: Double?

    var body: some View {
        GeometryReader { g in
            // On the Live TV page held sideways the small player has its own place; elsewhere it sits in a corner.
            let here = g.frame(in: .global)
            let dock = mini && c.isLive ? model.liveDock.flatMap { $0.width > 100 && here.intersects($0) ? $0 : nil } : nil
            let w = dock?.width ?? (mini ? min(270, max(190, g.size.width * 0.5)) : g.size.width)
            let h = dock?.height ?? (mini ? w * 9 / 16 : g.size.height)
            let x = dock.map { $0.midX - here.minX } ?? (mini ? (corner.x < 0.5 ? w / 2 + 12 : g.size.width - w / 2 - 12) + drag.width : g.size.width / 2)
            let y = dock.map { $0.midY - here.minY } ?? (mini ? (corner.y < 0.5 ? h / 2 + 12 : g.size.height - h / 2 - 12) + drag.height : g.size.height / 2)
            screen
                .frame(width: w, height: h)
                .clipShape(PlayerClip(mini: mini))
                .overlay { if mini { miniControls(g.size, docked: dock != nil) } }
                .shadow(color: .black.opacity(mini && dock == nil ? 0.6 : 0), radius: 18, y: 8)
                .position(x: x, y: y)
        }
        .accessibilityAddTraits(mini ? [] : .isModal)
        .sheet(isPresented: $showKeypad) {
            let near = model.liveChannelsForPanel(channel?.group)
            ClassicKeypad(find: { model.channel(numbered: $0, in: near) }) { ch in
                showKeypad = false
                let list = model.liveChannelsForPanel(ch.group)
                c.playFromList(model.panelItems(list), index: list.firstIndex { $0.id == ch.id } ?? 0)
                showControls()
            }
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
                        if docked { return }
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
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                .frame(width: 30, height: 30).background(Circle().fill(Color.black.opacity(0.6)))
                .padding(3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func setMini(_ on: Bool) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            model.playerMini = on
            showChannels = false
            controlsVisible = !on
        }
        if !on { scheduleHide() }
    }
    #else
    var body: some View { screen }
    private let mini = false
    #endif

    private var screen: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            #if os(iOS)
            VolumeHost().frame(width: 1, height: 1).allowsHitTesting(false)
            // Both surfaces stay in place: VLC keeps its drawable, and picture in picture stays ready.
            GeometryReader { g in
                VideoSurface(player: c.vlc)
                    .frame(width: g.size.width, height: g.size.height)
                    .scaleEffect(vlcFillScale(g.size))
            }
            .ignoresSafeArea()
            .clipped()
            AVSurface(player: c.av, pip: c.pip, fill: c.fill).ignoresSafeArea().opacity(c.usingAV ? 1 : 0).allowsHitTesting(false)
            if c.usingAlt {
                if c.altKind == .riggy {
                    RiggySurface(engine: c.riggy, pip: c.pip, fill: c.fill && !mini).ignoresSafeArea().allowsHitTesting(false)
                } else {
                    MpvSurface(player: c.mpv).ignoresSafeArea().allowsHitTesting(false)
                }
            }
            #else
            VideoSurface(player: c.vlc).ignoresSafeArea()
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
                PlayerGestureLayer(c: c) { controlsVisible ? hideControls() : showControls() }
                    .ignoresSafeArea()
            }
            subtitles
            #endif

            if c.buffering && c.error == nil {
                VStack(spacing: 12) {
                    ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(Theme.tv ? 2 : 1.4)
                    if !mini, c.reconnecting || c.providerBusy {
                        Text(c.providerBusy ? "Waiting for your provider…" : "Reconnecting…").font(Theme.small.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.6)))
                    }
                }
                .allowsHitTesting(false)
            }

            if let err = c.error {
                if mini { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 26)).foregroundColor(Theme.amber) } else { errorPanel(err) }
            } else if controlsVisible && !mini {
                #if os(iOS)
                phoneControls.transition(.opacity)
                #else
                controls.transition(.opacity)
                #endif
            }

            if let s = c.upNextSeconds, c.error == nil, !mini { upNextCard(s) }

            #if os(iOS)
            if showChannels {
                ChannelPanel(c: c) { withAnimation(.easeOut(duration: 0.2)) { showChannels = false } }
                    .transition(.move(edge: .leading))
            }
            #endif

            if let n = c.notice, !mini {
                VStack {
                    Text(n).font(Theme.body).foregroundColor(.white)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.7)))
                        .padding(.top, Theme.tv ? 60 : 24)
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
            c.start()
            scheduleHide()
        }
        .onDisappear {
            c.stop()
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
        .statusBarHidden(!mini)
        .persistentSystemOverlays(controlsVisible || mini ? .automatic : .hidden)
        #endif
    }

    // MARK: controls (iPhone and iPad)

    #if os(iOS)
    private var channel: Channel? { c.isLive ? c.current.flatMap { model.channel(for: $0.ref) } : nil }

    private var phoneControls: some View {
        GeometryReader { g in
            let wide = g.size.width > 600
            let box = c.isLive && model.settings.layout == .classic
            ZStack {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        roundButton("chevron.down", "Shrink the player") { setMini(true) }
                        if wide && !box { titleBlock }
                        Spacer(minLength: 4)
                        if let s = c.sleepAt {
                            Label(Fmt.clock(Int(s.timeIntervalSince1970 * 1000), use24h: model.settings.use24h), systemImage: "moon.fill")
                                .font(Theme.small.weight(.semibold)).foregroundColor(.white)
                                .padding(.horizontal, 10).frame(height: 42)
                                .background(Capsule().fill(Color.black.opacity(0.5)))
                        }
                        if c.usingAV {
                            AirPlayButton().frame(width: 42, height: 42).background(Circle().fill(Color.black.opacity(0.5))).accessibilityLabel("AirPlay")
                        }
                        if (c.usingAV || (c.usingAlt && c.altKind == .riggy)) && c.pip.possible {
                            roundButton("pip.enter", "Picture in picture") { c.pip.start() }
                        }
                        tracksMenu
                        moreMenu
                        roundButton("xmark", "Close") { close() }
                    }
                    .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 30)
                    .background(LinearGradient(colors: [Color.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: 10) {
                        if !wide && !box { titleBlock }
                        if box { ClassicInfoBar(channel: channel, title: c.current?.title ?? "", wide: wide) }
                        else if c.isLive { liveBar } else if c.canSeek { scrubBar }
                        actionRow
                    }
                    .padding(.horizontal, 20).padding(.top, 36).padding(.bottom, wide ? 8 : 20)
                    .background(LinearGradient(colors: [.clear, Color.black.opacity(0.85)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
                }

                HStack(spacing: wide ? 44 : 26) {
                    if c.items.count > 1 {
                        controlButton(c.isLive ? "chevron.up" : "backward.end.fill", c.isLive ? "Previous channel" : "Previous") { c.previous(); showControls() }
                    }
                    if c.canSeek { controlButton("gobackward.\(c.skipBack)", "Back \(c.skipBack) seconds") { c.seek(bySeconds: -c.skipBack); showControls() } }
                    controlButton(c.playing ? "pause.fill" : "play.fill", c.playing ? "Pause" : "Play", big: true) { c.togglePause(); showControls() }
                        .opacity(c.buffering ? 0 : 1)
                    if c.canSeek { controlButton("goforward.\(c.skipForward)", "Forward \(c.skipForward) seconds") { c.seek(bySeconds: c.skipForward); showControls() } }
                    if c.items.count > 1 {
                        controlButton(c.isLive ? "chevron.down" : "forward.end.fill", c.isLive ? "Next channel" : "Next") { c.next(); showControls() }
                    }
                }
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if c.isLive { Badge(text: "LIVE") }
                Text(c.current?.title ?? "").font(Theme.heading).foregroundColor(.white).lineLimit(1)
            }
            let sub = channel.flatMap { model.nowNext($0).0?.title } ?? c.current?.subtitle ?? ""
            if !sub.isEmpty { Text(sub).font(Theme.small).foregroundColor(Theme.muted).lineLimit(1) }
        }
    }

    /// Live: how far through the programme we are, and what's next.
    @ViewBuilder private var liveBar: some View {
        if let ch = channel {
            let (now, next) = model.nowNext(ch)
            if let now {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: now.progress(at: nowMs())).tint(Theme.accentBright)
                    HStack {
                        Text(Fmt.clock(now.start, use24h: model.settings.use24h))
                        Spacer()
                        if let next { Text("\(Fmt.clock(next.start, use24h: model.settings.use24h))  \(next.title)").lineLimit(1) }
                    }
                    .font(Theme.small).foregroundColor(Theme.muted).monospacedDigit()
                }
            }
        }
    }

    /// The film jumps when you let go, not at every step while dragging.
    private var scrubBar: some View {
        HStack(spacing: 12) {
            Text(Fmt.duration(scrub.map { Int($0 * Double(c.durationMs)) } ?? c.positionMs)).monospacedDigit()
            Slider(value: Binding(get: { scrub ?? c.fraction }, set: { scrub = $0 })) { editing in
                if editing { scrub = c.fraction; hideTask?.cancel() }
                else if let s = scrub { c.seek(toFraction: s); scrub = nil; scheduleHide() }
            }
            .tint(Theme.accentBright)
            Text("-" + Fmt.duration(max(0, c.durationMs - (scrub.map { Int($0 * Double(c.durationMs)) } ?? c.positionMs)))).monospacedDigit()
        }
        .font(Theme.small.weight(.semibold)).foregroundColor(.white)
    }

    private var actionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if c.isLive {
                    Button { withAnimation(.easeOut(duration: 0.2)) { showChannels = true }; hideControls() } label: { Label("Channels", systemImage: "list.bullet") }
                        .buttonStyle(PillButtonStyle(primary: true))
                    if model.settings.layout == .classic {
                        Button { showKeypad = true } label: { Label("Number", systemImage: "circle.grid.3x3.fill") }.buttonStyle(PillButtonStyle())
                    }
                    if c.canStartOver {
                        Button { c.startOver(); showControls() } label: { Label("Start over", systemImage: "arrow.uturn.backward") }.buttonStyle(PillButtonStyle())
                    }
                }
                if c.behindLive {
                    Button { c.goLive(); showControls() } label: { Label("Go live", systemImage: "dot.radiowaves.left.and.right") }.buttonStyle(PillButtonStyle(primary: true))
                }
                if let ch = channel {
                    Button { model.toggleFavourite(ch); showControls() } label: {
                        Label(model.isFavourite(ch.ref) ? "Saved" : "Favourite", systemImage: model.isFavourite(ch.ref) ? "heart.fill" : "heart")
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
        }
    }

    private func roundButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { roundIcon(icon) }.buttonStyle(.plain).accessibilityLabel(label)
    }
    private func roundIcon(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundColor(.white)
            .frame(width: 42, height: 42).background(Circle().fill(Color.black.opacity(0.5))).contentShape(Circle())
    }

    /// Subtitles from the RiggyIPTV engine (the other players draw their own).
    @ViewBuilder private var subtitles: some View {
        if c.usingAlt && c.altKind == .riggy && c.currentSubtitle >= 0 && c.error == nil {
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                let text = c.riggy.subtitleText
                VStack {
                    Spacer()
                    if !text.isEmpty {
                        Text(text).font(.system(size: mini ? 10 : 19, weight: .semibold)).foregroundColor(.white).multilineTextAlignment(.center)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.6)))
                            .padding(.horizontal, 20)
                            .padding(.bottom, mini ? 6 : controlsVisible ? 150 : 26)
                    }
                }
                .frame(maxWidth: .infinity)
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
        } label: {
            roundIcon("captions.bubble")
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
        } label: {
            roundIcon("ellipsis")
        }
        .accessibilityLabel("More options")
        .simultaneousGesture(TapGesture().onEnded { hideTask?.cancel() })
    }
    #endif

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

    private func errorPanel(_ text: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: Theme.tv ? 60 : 40)).foregroundColor(Theme.amber)
            Text(text).font(Theme.body).foregroundColor(.white).multilineTextAlignment(.center).frame(maxWidth: 700)
            if !c.errorDetail.isEmpty {
                Text(c.errorDetail).font(.system(size: 12)).foregroundColor(Theme.dim).multilineTextAlignment(.center).frame(maxWidth: 700)
            }
            HStack(spacing: 20) {
                Button("Try again") { c.retry() }.buttonStyle(PillButtonStyle(primary: true))
                if c.items.count > 1 { Button(c.isLive ? "Next channel" : "Next") { c.next() }.buttonStyle(PillButtonStyle()) }
                Button("Close") { close() }.buttonStyle(PillButtonStyle())
            }
            #if os(iOS)
            if model.playlists.count > 1 {
                Menu {
                    ForEach(model.playlists.filter { $0.id != model.activePlaylist?.id }) { p in
                        Button(p.name) { close(); model.selectPlaylist(p) }
                    }
                } label: {
                    Label("Switch to another playlist", systemImage: "arrow.triangle.2.circlepath")
                        .font(Theme.bodyBold).foregroundColor(Theme.accentBright)
                }
            }
            #endif
        }
        .padding(40)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.panel.opacity(0.95)))
        .padding()
    }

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
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled && c.error == nil && c.playing { hideControls() }
        }
    }

    private func close() {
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
    func path(in r: CGRect) -> Path {
        mini ? Path(roundedRect: r, cornerRadius: 16, style: .continuous) : Path(r.insetBy(dx: -600, dy: -600))
    }
}

/// Categories and channels down the left side of the player, like most IPTV players:
/// pick a category, then a channel, without leaving the picture.
struct ChannelPanel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    let onClose: () -> Void
    @State private var group: String?
    @State private var ready = false

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                panel
                    .frame(width: min(g.size.width * 0.9, g.size.width > g.size.height ? 620 : 520))
                    .background(Theme.bg.opacity(0.95).ignoresSafeArea())
                Color.black.opacity(0.35).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onClose)
            }
        }
        .onAppear {
            if !ready {
                ready = true
                if let ref = c.current?.ref, let ch = model.channel(for: ref) { group = ch.group }
            }
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { if $0.translation.width < -60 { onClose() } })
    }

    private var panel: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        groupRow(nil, "All channels")
                        ForEach(model.liveGroupsForPanel, id: \.self) { groupRow($0, $0) }
                    }
                    .padding(.vertical, 8)
                }
                .onAppear { if let g = group { proxy.scrollTo(g, anchor: .center) } }
            }
            .frame(width: 170)
            .background(Color.white.opacity(0.04))

            channelsList
        }
        .padding(.leading, 4)
    }

    private func groupRow(_ g: String?, _ title: String) -> some View {
        let on = group == g
        return Button { group = g } label: {
            Text(title).font(Theme.small.weight(on ? .bold : .regular))
                .foregroundColor(on ? .white : Theme.muted)
                .lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.accent.opacity(0.55) : .clear))
        }
        .buttonStyle(.plain)
        .id(g ?? "__all")
    }

    private var channelsList: some View {
        let chans = model.liveChannelsForPanel(group)
        let currentKey = c.current?.ref.key
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(chans.enumerated()), id: \.element.id) { i, ch in
                        let on = ch.ref.key == currentKey
                        Button {
                            c.playFromList(model.panelItems(chans), index: i)
                            onClose()
                        } label: {
                            HStack(spacing: 10) {
                                RemoteImage(url: ch.logo, fit: true, placeholder: "tv")
                                    .frame(width: 46, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.number > 0 ? "\(ch.number)  \(ch.name)" : ch.name)
                                        .font(Theme.small.weight(.semibold)).foregroundColor(.white).lineLimit(1)
                                    if let now = model.nowNext(ch).0 {
                                        Text(now.title).font(.system(size: 12)).foregroundColor(Theme.dim).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                if on { Image(systemName: "play.fill").font(.system(size: 12)).foregroundColor(Theme.accentBright) }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.white.opacity(0.12) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(ch.ref.key)
                    }
                    if chans.isEmpty {
                        Text("No channels in this category.").font(Theme.small).foregroundColor(Theme.dim).padding(20)
                    }
                }
                .padding(8)
            }
            .onAppear { if let k = currentKey { proxy.scrollTo(k, anchor: .center) } }
            .onChange(of: group) { _ in if let k = currentKey { proxy.scrollTo(k, anchor: .center) } }
        }
    }
}
#endif
