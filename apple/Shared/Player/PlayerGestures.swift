#if os(iOS)
import SwiftUI
import UIKit
import AVKit
import MediaPlayer

/// AirPlay button: sends the picture to an Apple TV or AirPlay-enabled TV.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.prioritizesVideoDevices = true
        v.tintColor = .white
        v.activeTintColor = UIColor(Theme.accentBright)
        v.backgroundColor = .clear
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Changes the phone's own volume. iOS only allows this through its volume control, so a hidden one
/// sits in the player (which also stops the system volume pop-up covering the picture).
enum SystemVolume {
    static let view: MPVolumeView = {
        let v = MPVolumeView(frame: CGRect(x: -400, y: -400, width: 40, height: 40))
        v.alpha = 0.01
        v.isUserInteractionEnabled = false
        return v
    }()
    static var level: Float { AVAudioSession.sharedInstance().outputVolume }
    static func set(_ value: Float) {
        guard let slider = view.subviews.compactMap({ $0 as? UISlider }).first else { return }
        slider.value = max(0, min(1, value))
        slider.sendActions(for: .valueChanged)
    }
}

struct VolumeHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        v.addSubview(SystemVolume.view)
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Touch controls over the picture:
/// tap shows/hides the controls; double-tap left/right skips 10 s (fill/fit on live TV);
/// swipe up/down on the left edge for brightness, the right edge for volume, the middle to change channel;
/// pinch to fill the screen or fit the picture.
struct PlayerGestureLayer: View {
    @ObservedObject var c: PlayerController
    let toggleControls: () -> Void

    private enum Zone { case brightness, volume, middle }
    @State private var zone: Zone?
    @State private var startLevel: Float = 0
    @State private var hud: (icon: String, level: Float)?
    @State private var hudToken = 0
    @State private var skip: (left: Bool, token: Int)?

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { p in doubleTap(at: p, width: g.size.width) }
                    .onTapGesture(count: 1) { toggleControls() }
                    .gesture(drag(size: g.size))
                    .simultaneousGesture(MagnificationGesture().onEnded { s in
                        if s > 1.08 && !c.fill { c.fill = true; c.notice = "Filling the screen" }
                        else if s < 0.92 && c.fill { c.fill = false; c.notice = "Whole picture" }
                    })

                if let hud {
                    HStack(spacing: 10) {
                        Image(systemName: hud.icon).font(.system(size: 18, weight: .semibold))
                        ProgressView(value: Double(hud.level)).tint(.white).frame(width: 120)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .allowsHitTesting(false)
                }

                if let skip {
                    HStack {
                        if !skip.left { Spacer() }
                        Label(skip.left ? "10 s" : "10 s", systemImage: skip.left ? "gobackward.10" : "goforward.10")
                            .labelStyle(.iconOnly)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 90, height: 90)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                            .padding(.horizontal, g.size.width * 0.12)
                        if skip.left { Spacer() }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
        }
    }

    private func doubleTap(at p: CGPoint, width: CGFloat) {
        guard c.canSeek else {
            c.fill.toggle()
            c.notice = c.fill ? "Filling the screen" : "Whole picture"
            return
        }
        let left = p.x < width / 2
        c.seek(bySeconds: left ? -10 : 10)
        let token = (skip?.token ?? 0) + 1
        withAnimation(.easeOut(duration: 0.15)) { skip = (left, token) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if skip?.token == token { withAnimation { skip = nil } }
        }
    }

    private func drag(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { v in
                if zone == nil {
                    guard abs(v.translation.height) > abs(v.translation.width) else { return }
                    let x = v.startLocation.x / max(1, size.width)
                    zone = x < 0.3 ? .brightness : x > 0.7 ? .volume : .middle
                    startLevel = zone == .brightness ? Float(UIScreen.main.brightness) : SystemVolume.level
                }
                let delta = Float(-v.translation.height / max(1, size.height * 0.75))
                let level = max(0, min(1, startLevel + delta))
                switch zone {
                case .brightness:
                    UIScreen.main.brightness = CGFloat(level)
                    showHud("sun.max.fill", level)
                case .volume:
                    SystemVolume.set(level)
                    showHud(level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", level)
                default:
                    break
                }
            }
            .onEnded { v in
                if zone == .middle && c.isLive && c.items.count > 1 && abs(v.translation.height) > 60 {
                    if v.translation.height < 0 { c.next() } else { c.previous() }
                }
                zone = nil
            }
    }

    private func showHud(_ icon: String, _ level: Float) {
        hud = (icon, level)
        hudToken += 1
        let token = hudToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if hudToken == token { withAnimation { hud = nil } }
        }
    }
}
#endif
