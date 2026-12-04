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
/// The view mpv draws into.
/// The RiggyIPTV engine's picture; it follows the view's size by itself.
struct RiggySurface: UIViewRepresentable {
    let engine: RiggyEngine
    let pip: PipState
    func makeUIView(context: Context) -> UIView {
        pip.attachSample(engine.view.displayLayer, playback: engine.pipPlayback)
        return engine.view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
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
    @State private var hideTask: Task<Void, Never>?
    @FocusState private var surfaceFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    let onClose: () -> Void

    init(request: PlayerRequest, model: AppModel, onClose: @escaping () -> Void) {
        _c = StateObject(wrappedValue: PlayerController(request: request, model: model))
        self.onClose = onClose
    }

    var body: some View {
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
                    RiggySurface(engine: c.riggy, pip: c.pip).ignoresSafeArea().allowsHitTesting(false)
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
            PlayerGestureLayer(c: c) { controlsVisible ? hideControls() : showControls() }
                .ignoresSafeArea()
            #endif

            if c.buffering && c.error == nil {
                VStack(spacing: 12) {
                    ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(Theme.tv ? 2 : 1.4)
                    if c.reconnecting {
                        Text("Reconnecting…").font(Theme.small.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.6)))
                    }
                }
                .allowsHitTesting(false)
            }

            if let err = c.error { errorPanel(err) }
            else if controlsVisible { controls.transition(.opacity) }

            if let s = c.upNextSeconds, c.error == nil { upNextCard(s) }

            #if os(iOS)
            if showChannels {
                ChannelPanel(c: c) { withAnimation(.easeOut(duration: 0.2)) { showChannels = false } }
                    .transition(.move(edge: .leading))
            }
            #endif

            if let n = c.notice {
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
        .statusBarHidden(true)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        #endif
    }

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
                #if os(iOS)
                if let s = c.sleepAt {
                    Label(Fmt.clock(Int(s.timeIntervalSince1970 * 1000), use24h: model.settings.use24h), systemImage: "moon.fill")
                        .font(Theme.small.weight(.semibold)).foregroundColor(.white)
                        .padding(.horizontal, 10).frame(height: 40)
                        .background(Capsule().fill(.ultraThinMaterial))
                }
                if c.usingAV {
                    AirPlayButton()
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(.ultraThinMaterial))
                        .accessibilityLabel("AirPlay")
                }
                if c.isLive {
                    Button { showChannels = true; hideControls() } label: {
                        Image(systemName: "list.bullet").font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                            .frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial))
                    }
                    .accessibilityLabel("Channels")
                }
                tracksMenu
                moreMenu
                if (c.usingAV || (c.usingAlt && c.altKind == .riggy)) && c.pip.possible {
                    Button { c.pip.start() } label: {
                        Image(systemName: "pip.enter").font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                            .frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial))
                    }
                    .accessibilityLabel("Picture in picture")
                }
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                        .frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial))
                }
                .accessibilityLabel("Close")
                #endif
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
                        #if os(iOS)
                        Slider(value: Binding(
                            get: { c.durationMs > 0 ? Double(c.positionMs) / Double(c.durationMs) : 0 },
                            set: { c.seek(toFraction: $0) }
                        )).tint(Theme.blueBright)
                        #else
                        ProgressView(value: c.durationMs > 0 ? Double(c.positionMs) / Double(c.durationMs) : 0).tint(Theme.blueBright)
                        #endif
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
            Image(systemName: "captions.bubble").font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                .frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial))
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
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                .frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial))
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
                        .font(Theme.bodyBold).foregroundColor(Theme.blueBright)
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
                    .background(Color(red: 0.03, green: 0.06, blue: 0.13).opacity(0.94).ignoresSafeArea())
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
                .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.blue.opacity(0.55) : .clear))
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
                                if on { Image(systemName: "play.fill").font(.system(size: 12)).foregroundColor(Theme.blueBright) }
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
