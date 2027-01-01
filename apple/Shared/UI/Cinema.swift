#if os(iOS)
import AVFoundation
import CoreMotion
import SwiftUI
import UIKit

// The film look of the app: pictures with depth that turn as the phone is tilted, metal that catches the
// light, focus that falls away at the edges, and a fine grain over the black.

/// Something that moves with the phone.
@MainActor protocol StageMember: AnyObject { func stage(_ s: Stage) }

/// The one clock behind everything that moves. It runs only while something on the screen needs it, and
/// after a while without movement it comes to rest, so a phone left on a table isn't kept busy.
@MainActor final class Stage {
    static let shared = Stage()

    /// How the phone is held compared with a moment ago, -1 to 1 in both directions.
    private(set) var tilt = CGPoint.zero
    /// A slow sway of its own, -1 to 1.
    private(set) var drift = 0.0
    /// Reduce Motion or Low Power Mode is on: everything stands still.
    private(set) var quiet = false

    private let motion = CMMotionManager()
    private let members = NSHashTable<AnyObject>.weakObjects()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var base: CGPoint?
    private var energy = 1.0
    private var phase = 0.0

    private init() {
        for n in [UIAccessibility.reduceMotionStatusDidChangeNotification, .NSProcessInfoPowerStateDidChange, UIApplication.willEnterForegroundNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Stage.shared.refresh() } }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Stage.shared.stop() }
        }
        refresh()
    }

    func join(_ m: StageMember) { members.add(m); wake(); start(); m.stage(self) }
    func leave(_ m: StageMember) { members.remove(m); if members.allObjects.isEmpty { stop() } }
    /// Moves again for a while, after a touch or a new page.
    func wake() { energy = 1 }

    private func refresh() {
        quiet = UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled
        if quiet { tilt = .zero; drift = 0; stop(); tell() } else if !members.allObjects.isEmpty { wake(); start() }
    }

    private final class Ticker: NSObject {
        @objc func tick(_ l: CADisplayLink) { MainActor.assumeIsolated { Stage.shared.tick(l) } }
    }

    private func start() {
        guard link == nil, !quiet else { return }
        last = 0; base = nil
        link = CADisplayLink(target: Ticker(), selector: #selector(Ticker.tick(_:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
        if motion.isDeviceMotionAvailable { motion.deviceMotionUpdateInterval = 1.0 / 60; motion.startDeviceMotionUpdates() }
    }

    private func stop() {
        link?.invalidate(); link = nil
        motion.stopDeviceMotionUpdates()
    }

    /// All of it as one change: a change made by itself is sent to the screen by itself, and a dozen of those
    /// for every picture drawn is what makes everything else stutter.
    private func tell() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for m in members.allObjects { (m as? StageMember)?.stage(self) }
        CATransaction.commit()
    }

    private func tick(_ l: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 60 : min(0.05, l.timestamp - last)
        last = l.timestamp
        let before = (tilt, drift)
        #if DEBUG
        if let t = DemoMode.value("-demoTilt").flatMap({ Double($0) }) { tilt = CGPoint(x: t, y: t / 2); tell(); return }
        #endif
        if let g = motion.deviceMotion?.gravity {
            var p: CGPoint
            switch (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation {
            case .landscapeLeft: p = CGPoint(x: g.y, y: g.z)
            case .landscapeRight: p = CGPoint(x: -g.y, y: g.z)
            case .portraitUpsideDown: p = CGPoint(x: -g.x, y: g.z)
            default: p = CGPoint(x: g.x, y: g.z)
            }
            // What counts as straight follows the hand slowly, however the phone is being held.
            var b = base ?? p
            b.x += (p.x - b.x) * min(1, dt / 3.5); b.y += (p.y - b.y) * min(1, dt / 3.5)
            base = b
            func bend(_ v: Double) -> Double { v / (1 + abs(v)) * 1.35 }
            let to = CGPoint(x: max(-1, min(1, bend((p.x - b.x) * 3.2))), y: max(-1, min(1, bend((p.y - b.y) * 3.2))))
            let k = 1 - exp(-dt / 0.14)
            tilt.x += (to.x - tilt.x) * k; tilt.y += (to.y - tilt.y) * k
            if hypot(p.x - b.x, p.y - b.y) > 0.05 { energy = max(energy, 0.6) }
        }
        energy = max(0, energy - dt / 22)
        phase += dt * 0.55 * min(1, energy * 3)
        drift = sin(phase)
        if abs(tilt.x - before.0.x) + abs(tilt.y - before.0.y) + abs(drift - before.1) > 0.0004 { tell() }
    }
}

// MARK: pictures with depth

/// One of the filmed objects: a short film of the camera moving round it, played by the phone's video
/// hardware at 60 pictures a second, or a still where there's no film. Both shift a little as the phone is
/// tilted. The film ends where it starts, so it goes round without a seam.
struct LivingPicture: UIViewRepresentable {
    let name: String
    var plays = true
    func makeUIView(context: Context) -> LivingPictureView { let v = LivingPictureView(name); v.plays = plays; return v }
    func updateUIView(_ v: LivingPictureView, context: Context) { v.plays = plays }
}

extension Notification.Name { static let livingPicturesCovered = Notification.Name("livingPicturesCovered") }

final class LivingPictureView: UIView, StageMember {
    private let name: String
    private let still = CALayer()
    private let film = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var size: CGFloat = 0
    /// Where it has shifted to.
    private var at = CGPoint.zero
    private var watches: [NSObjectProtocol] = []
    /// Something fills the screen in front of every picture, so none needs to play.
    static var covered = false { didSet { if covered != oldValue { NotificationCenter.default.post(name: .livingPicturesCovered, object: nil) } } }
    /// How much it shifts with the phone, 0 to 1.
    var sway: CGFloat = 1 { didSet { if sway != oldValue { stage(.shared) } } }
    /// Set to false to hold the picture where it is.
    var plays = true { didSet { if plays != oldValue { refresh() } } }

    init(_ name: String) {
        self.name = name
        super.init(frame: .zero)
        #if DEBUG
        Living.born(self)
        #endif
        isUserInteractionEnabled = false
        clipsToBounds = true
        still.contentsGravity = .resizeAspectFill; film.videoGravity = .resizeAspectFill
        layer.addSublayer(still); layer.addSublayer(film)
        for n in [UIApplication.didEnterBackgroundNotification, UIApplication.didBecomeActiveNotification,
                  UIAccessibility.reduceMotionStatusDidChangeNotification, .NSProcessInfoPowerStateDidChange, .livingPicturesCovered] {
            watches.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } })
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { watches.forEach(NotificationCenter.default.removeObserver) }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // A little larger than the card, to have room to shift.
        for l in [still, film] as [CALayer] {
            l.bounds = CGRect(x: 0, y: 0, width: bounds.width * 1.06, height: bounds.height * 1.06)
            l.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        CATransaction.commit()
        let s = min(1080, max(bounds.width, bounds.height) * 1.06 * (window?.screen.scale ?? 3))
        if s > size * 1.2 { size = s; loadStill() }
        stage(.shared)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { Stage.shared.leave(self) } else { Stage.shared.join(self) }
        refresh()
    }

    private func refresh() {
        let quiet = UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled
        guard plays, !quiet, !Self.covered, window != nil, UIApplication.shared.applicationState != .background else { player?.pause(); return }
        #if DEBUG
        // A pretend phone has no video hardware: there the films would take everything it has.
        if DemoMode.active && !DemoMode.args.contains("-demoFilms") { return }
        #endif
        if player == nil, let url = Bundle.main.url(forResource: name, withExtension: "mp4") {
            let p = AVQueuePlayer()
            p.isMuted = true
            // Decoration: it must not go to the television, keep the screen on or wait for the network.
            p.allowsExternalPlayback = false
            p.preventsDisplaySleepDuringVideoPlayback = false
            p.automaticallyWaitsToMinimizeStalling = false
            looper = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: url))
            film.player = p
            player = p
        }
        player?.play()
    }

    /// Out of sight: lets go of the film, so its first picture stands there again. A film takes a good deal of memory.
    func rest() {
        guard !plays, player != nil else { return }
        player?.pause(); looper?.disableLooping(); looper = nil
        film.player = nil; player = nil
    }

    func stage(_ s: Stage) {
        let x = -s.tilt.x * bounds.width * 0.02 * sway, y = s.tilt.y * bounds.height * 0.025 * sway
        guard abs(x - at.x) > 0.02 || abs(y - at.y) > 0.02 else { return }
        at = CGPoint(x: x, y: y)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let shift = CATransform3DMakeTranslation(x, y, 0)
        still.transform = shift; film.transform = shift
        CATransaction.commit()
    }

    /// The film's first picture (it shows until the film has started), or the still.
    private func loadStill() {
        let name = name, size = size
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"), let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return }
            let p = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                                                                 kCGImageSourceThumbnailMaxPixelSize: Int(size)] as CFDictionary)
            DispatchQueue.main.async {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                self?.still.contents = p
                CATransaction.commit()
            }
        }
    }
}

/// A metal edge whose highlights travel round it as the phone is tilted.
struct MetalEdge: UIViewRepresentable {
    var radius: CGFloat = 22
    var width: CGFloat = 1
    func makeUIView(context: Context) -> MetalEdgeView { MetalEdgeView(radius, width) }
    func updateUIView(_ v: MetalEdgeView, context: Context) {}
}

final class MetalEdgeView: UIView, StageMember {
    private let metal = CAGradientLayer(), shape = CAShapeLayer()
    private let radius: CGFloat, line: CGFloat
    private var angle = -99.0
    /// How much the light moves, 0 to 1.
    var sway: CGFloat = 1 { didSet { if sway != oldValue { stage(.shared) } } }

    init(_ radius: CGFloat, _ line: CGFloat) {
        self.radius = radius; self.line = line
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        func c(_ v: UInt32, _ a: CGFloat) -> CGColor {
            UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: a).cgColor
        }
        metal.colors = [c(0xFFF8F2, 0.85), c(0xA39B97, 0.38), c(0x5A5553, 0.20), c(0x5A5553, 0.20), c(0xD8D0CB, 0.55)]
        metal.locations = [0, 0.2, 0.42, 0.72, 1]
        shape.fillColor = nil; shape.strokeColor = UIColor.white.cgColor; shape.lineWidth = line
        metal.mask = shape
        layer.addSublayer(metal)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        metal.frame = bounds; shape.frame = bounds
        shape.path = UIBezierPath(roundedRect: bounds.insetBy(dx: line / 2, dy: line / 2), cornerRadius: max(0, radius - line / 2)).cgPath
        CATransaction.commit()
        stage(.shared)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { Stage.shared.leave(self) } else { Stage.shared.join(self) }
    }

    func stage(_ s: Stage) {
        // The light starts at the top left and swings round by up to 80 degrees.
        let a = -Double.pi * 0.75 + (s.tilt.x * 1.4 + s.drift * 0.25) * Double(sway)
        // Nothing to see in less than a tenth of a degree, and every change makes the layer be drawn again.
        guard abs(a - angle) > 0.002 else { return }
        angle = a
        CATransaction.begin(); CATransaction.setDisableActions(true)
        metal.startPoint = CGPoint(x: 0.5 + cos(a) * 0.62, y: 0.5 + sin(a) * 0.62)
        metal.endPoint = CGPoint(x: 0.5 - cos(a) * 0.62, y: 0.5 - sin(a) * 0.62)
        CATransaction.commit()
    }
}

/// The tilt for SwiftUI views, a few times fewer than the screen draws.
@MainActor private final class TiltBox: ObservableObject, StageMember {
    @Published var x = 0.0
    @Published var y = 0.0
    func stage(_ s: Stage) {
        let nx = s.tilt.x + s.drift * 0.18, ny = s.tilt.y
        if abs(nx - x) > 0.006 { x = nx }
        if abs(ny - y) > 0.006 { y = ny }
    }
}

/// A poster that turns slightly with the phone, with light sliding over it.
struct Tilting: ViewModifier {
    var radius: CGFloat = Theme.corner
    @StateObject private var box = TiltBox()
    func body(content: Content) -> some View {
        content
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.30), .init(color: .white.opacity(0.17), location: 0.48), .init(color: .clear, location: 0.66)],
                               startPoint: UnitPoint(x: -0.5 + box.x, y: 0), endPoint: UnitPoint(x: 1.0 + box.x, y: 1))
                    .blendMode(.screen)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .allowsHitTesting(false)
            }
            .overlay { MetalEdge(radius: radius) }
            .rotation3DEffect(.degrees(box.x * 9), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .rotation3DEffect(.degrees(-box.y * 7), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .shadow(color: .black.opacity(0.75), radius: 22, x: -box.x * 10, y: 14)
            .onAppear { Stage.shared.join(box) }
            .onDisappear { Stage.shared.leave(box) }
    }
}

// MARK: focus

/// A page a little nearer than it should be, for changing from one to another. (Blurring a whole page
/// looks more like a lens, but costs the phone more than it's worth.)
private struct Defocus: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View { content.opacity(1 - amount).scaleEffect(1 + 0.018 * amount) }
}

extension AnyTransition {
    /// One page loses focus while the next one finds it.
    @MainActor static var rackFocus: AnyTransition {
        UIAccessibility.isReduceMotionEnabled ? .opacity : .modifier(active: Defocus(amount: 1), identity: Defocus(amount: 0))
    }
}

extension View {
    /// Cards near the ends of a row fall out of focus, as if the lens were on the middle ones.
    @ViewBuilder func rowDepth() -> some View {
        if #available(iOS 17, *) {
            scrollTransition(.interactive, axis: .horizontal) { c, p in
                c.scaleEffect(1 - abs(p.value) * 0.07).opacity(1 - abs(p.value) * 0.45)
            }
        } else { self }
    }

    /// The same for a page of posters, much lighter so nothing gets hard to read.
    @ViewBuilder func gridDepth() -> some View {
        if #available(iOS 17, *) {
            scrollTransition(.interactive, axis: .vertical) { c, p in
                c.scaleEffect(1 - abs(p.value) * 0.05).opacity(1 - abs(p.value) * 0.4)
            }
        } else { self }
    }
}

/// A poster that opens into its own page.
struct DetailLink<Destination: View, Label: View>: View {
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label
    @Namespace private var space

    var body: some View {
        if #available(iOS 18, *) {
            NavigationLink { destination().navigationTransition(.zoom(sourceID: "poster", in: space)) } label: { label() }
                .buttonStyle(CardButtonStyle())
                .matchedTransitionSource(id: "poster", in: space)
        } else {
            NavigationLink { destination() } label: { label() }.buttonStyle(CardButtonStyle())
        }
    }
}

// MARK: film stock

/// Fine grain, so large dark areas look like film and don't show bands.
struct FilmGrain: View {
    var strength = 0.05
    private static let tile: UIImage = {
        let n = 192
        var rng = SystemRandomNumberGenerator()
        var px = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            // Light and dark specks around nothing: grey level in the colour, how much of it in the alpha.
            let v = (Double.random(in: -1...1, using: &rng) + Double.random(in: -1...1, using: &rng)) / 2
            let a = UInt8(min(255, abs(v) * 255)), c = v > 0 ? a : 0
            px[i * 4] = c; px[i * 4 + 1] = c; px[i * 4 + 2] = c; px[i * 4 + 3] = a
        }
        let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        return ctx?.makeImage().map { UIImage(cgImage: $0, scale: 2, orientation: .up) } ?? UIImage()
    }()
    var body: some View {
        Image(uiImage: Self.tile).resizable(resizingMode: .tile).opacity(strength).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The app's background: black with a breath of red, darker towards the corners.
struct FilmBackground: View {
    @Environment(\.leftHalf) private var left
    var body: some View {
        ZStack {
            // The red comes in from the outer corner, so that nothing's to be seen of where the page ends beside the picture.
            Theme.background.scaleEffect(x: left ? -1 : 1)
            RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .init(x: left ? 0.4 : 0.6, y: 0.35), startRadius: 160, endRadius: 760)
            FilmGrain(strength: 0.045)
        }
        .ignoresSafeArea()
    }
}

/// The page has only the left part of the screen; at its right there's the picture.
private struct LeftHalfKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var leftHalf: Bool { get { self[LeftHalfKey.self] } set { self[LeftHalfKey.self] = newValue } }
}

// MARK: a film's own page

/// The film's picture across the top of its page: it comes into focus, moves in very slowly, and falls out
/// of focus behind the text as you scroll. Its colours light the page below.
struct FilmHero: View {
    let image: String
    let poster: String
    /// Only part of the screen is there for the page.
    var short = false
    @Environment(\.verticalSizeClass) private var size
    @State private var near = false
    @State private var sharp = false
    @State private var light: Color?

    var body: some View {
        let low = size == .compact
        let height: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 520 : low || short ? 230 : 360
        let still = UIAccessibility.isReduceMotionEnabled
        GeometryReader { g in
            let y = g.frame(in: .named("page")).minY
            let up = max(0, -y), pull = max(0, y)
            ZStack {
                // The page's light, taken from the picture.
                RadialGradient(colors: [(light ?? .clear).opacity(0.5), (light ?? .clear).opacity(0.18), .clear], center: .init(x: 0.6, y: 0.45), startRadius: 10, endRadius: height * 1.1)
                    .frame(height: height * 2.1).frame(height: height, alignment: .top)
                // Without a wide picture the poster stands in, softly, behind the sharp one.
                Group { if image.isBlank { SoftPicture(url: poster) } else { RemoteImage(url: image, placeholder: "") } }
                    .frame(width: g.size.width, height: height + pull)
                    .scaleEffect(near && !still ? 1.12 : 1.02, anchor: .init(x: 0.55, y: 0.4))
                    .blur(radius: image.isBlank ? 0 : (sharp || still ? 0 : 14) + min(18, up / 14), opaque: true)
                    .clipped()
                    .overlay { FilmGrain(strength: 0.07) }
                    .overlay { RadialGradient(colors: [.clear, .black.opacity(0.5)], center: .center, startRadius: height * 0.4, endRadius: height * 1.15) }
                    .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom).frame(height: 110) }
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.45), .init(color: .black.opacity(0.35), location: 0.8), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .mask {
                        // Sideways the picture stops short of the screen's edges, so it fades out instead.
                        LinearGradient(stops: [.init(color: .black.opacity(low ? 0 : 1), location: 0), .init(color: .black, location: 0.14),
                                               .init(color: .black, location: 0.86), .init(color: .black.opacity(low ? 0 : 1), location: 1)], startPoint: .leading, endPoint: .trailing)
                    }
                    // The picture is further away than the text, so it moves less.
                    .offset(y: pull > 0 ? -pull / 2 : up * 0.42)
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeOut(duration: 0.9).delay(0.15)) { sharp = true }
            withAnimation(.easeInOut(duration: 26).repeatForever(autoreverses: true)) { near = true }
        }
        .task(id: poster) {
            let c = await Darkroom.shared.light(of: poster.ifBlank(image))
            withAnimation(.easeOut(duration: 0.8)) { light = c.map { Color(uiColor: $0) } }
        }
    }
}
#endif
