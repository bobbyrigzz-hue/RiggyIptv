import SwiftUI
import UIKit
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

struct PlayerView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var c: PlayerController
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @FocusState private var surfaceFocused: Bool
    let onClose: () -> Void

    init(request: PlayerRequest, model: AppModel, onClose: @escaping () -> Void) {
        _c = StateObject(wrappedValue: PlayerController(request: request, model: model))
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: c.vlc).ignoresSafeArea()

            #if os(tvOS)
            // Invisible full-screen button that receives remote presses while the controls are hidden.
            Button(action: { showControls() }) { Color.clear }
                .buttonStyle(InvisibleButtonStyle())
                .focused($surfaceFocused)
                .disabled(controlsVisible && c.error == nil)
                .onMoveCommand(perform: handleMove)
                .onPlayPauseCommand { c.togglePause(); showControls() }
            #else
            Color.clear.contentShape(Rectangle())
                .onTapGesture { controlsVisible ? hideControls() : showControls() }
            #endif

            if c.buffering && c.error == nil {
                ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(Theme.tv ? 2 : 1.4)
            }

            if let err = c.error { errorPanel(err) }
            else if controlsVisible { controls.transition(.opacity) }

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
            c.start()
            scheduleHide()
        }
        .onDisappear {
            c.stop()
            setIdleTimer(disabled: false)
        }
        #if os(tvOS)
        .onExitCommand {
            if controlsVisible && c.error == nil { hideControls() } else { close() }
        }
        #endif
        .preferredColorScheme(.dark)
        #if os(iOS)
        .statusBarHidden(true)
        #endif
    }

    // MARK: controls

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.current?.title ?? "").font(Theme.title).foregroundColor(.white).lineLimit(1)
                    if let sub = c.current?.subtitle, !sub.isEmpty {
                        Text(sub).font(Theme.body).foregroundColor(Theme.muted).lineLimit(1)
                    }
                    if c.isLive, let ref = c.current?.ref, let ch = model.channel(for: ref) {
                        let (now, next) = model.nowNext(ch)
                        if let now { Text("Now: \(now.title)").font(Theme.small).foregroundColor(Theme.muted).lineLimit(1) }
                        if let next { Text("Next \(Fmt.clock(next.start, use24h: model.settings.use24h)): \(next.title)").font(Theme.small).foregroundColor(Theme.dim).lineLimit(1) }
                    }
                }
                Spacer()
                #if os(iOS)
                Button(action: close) {
                    Image(systemName: "xmark").font(.title2.weight(.semibold)).foregroundColor(.white)
                        .frame(width: 44, height: 44).background(Circle().fill(Color.black.opacity(0.5)))
                }
                #endif
            }
            .padding(Theme.tv ? 60 : 20)
            .background(LinearGradient(colors: [Color.black.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom))

            Spacer()

            VStack(spacing: 14) {
                if c.canSeek {
                    #if os(iOS)
                    Slider(value: Binding(
                        get: { c.durationMs > 0 ? Double(c.positionMs) / Double(c.durationMs) : 0 },
                        set: { c.seek(toFraction: $0) }
                    )).tint(Theme.blue)
                    #else
                    ProgressView(value: c.durationMs > 0 ? Double(c.positionMs) / Double(c.durationMs) : 0).tint(Theme.blue)
                    #endif
                    HStack {
                        Text(Fmt.duration(c.positionMs))
                        Spacer()
                        Text("-" + Fmt.duration(max(0, c.durationMs - c.positionMs)))
                    }
                    .font(Theme.small).foregroundColor(Theme.muted)
                }
                HStack(spacing: Theme.tv ? 30 : 22) {
                    if c.items.count > 1 {
                        controlButton(c.isLive ? "chevron.up" : "backward.end.fill", c.isLive ? "Previous channel" : "Previous") { c.previous(); showControls() }
                    }
                    if c.canSeek {
                        controlButton("gobackward.10", "Back 10 seconds") { c.seek(bySeconds: -10); showControls() }
                    }
                    controlButton(c.playing ? "pause.fill" : "play.fill", c.playing ? "Pause" : "Play") { c.togglePause(); showControls() }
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
                #if os(tvOS)
                Text(c.isLive ? "Up / Down: change channel   ·   Back: hide controls" : "Left / Right: skip   ·   Back: hide controls")
                    .font(Theme.small).foregroundColor(Theme.dim)
                #endif
            }
            .padding(Theme.tv ? 60 : 20)
            .background(LinearGradient(colors: [.clear, Color.black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
        }
    }

    private func controlButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: Theme.tv ? 34 : 24, weight: .semibold))
                .frame(width: Theme.tv ? 90 : 52, height: Theme.tv ? 90 : 52)
        }
        .buttonStyle(RoundIconButtonStyle())
        .accessibilityLabel(label)
    }

    private func errorPanel(_ text: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: Theme.tv ? 60 : 40)).foregroundColor(Theme.amber)
            Text(text).font(Theme.body).foregroundColor(.white).multilineTextAlignment(.center).frame(maxWidth: 700)
            HStack(spacing: 20) {
                Button("Try again") { c.retry() }.buttonStyle(PillButtonStyle(primary: true))
                if c.items.count > 1 { Button(c.isLive ? "Next channel" : "Next") { c.next() }.buttonStyle(PillButtonStyle()) }
                Button("Close") { close() }.buttonStyle(PillButtonStyle())
            }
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
