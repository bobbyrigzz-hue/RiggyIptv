#if os(iOS)
import SwiftUI
import UIKit

/// The opening: a metal iris that opens as the playlist loads. This part decides how far it has got.
/// The number is the real progress of the four lists; the picture only follows it.
@MainActor
final class Opening: ObservableObject {
    enum Kind {
        /// No playlist yet: a short opening with just the name.
        case intro
        /// Everything was saved last time, so it only takes a moment.
        case quick
        case full
    }
    struct Part { let name: String; var total: Int?; var shown = 0; var since: Double = 0; var suffix = "" }

    let kind: Kind
    private weak var model: AppModel?
    @Published private(set) var percent = 0
    @Published private(set) var message = "Connecting to your provider"
    @Published private(set) var parts = [Part(name: "Channels"), Part(name: "Movies"), Part(name: "Series"), Part(name: "TV guide")]
    @Published private(set) var failure: String?
    @Published private(set) var canLeave = false
    /// 0 while loading, then up to 1.4 as the camera flies in and the app appears.
    @Published private(set) var leaving: Double = 0
    private(set) var progress: Double = 0
    private var stage = 0
    private var clock: Double = 0
    private var stageSince: Double = 0
    private var hurry = false
    private let calm = UIAccessibility.isReduceMotionEnabled
    private static let ends: [Double] = [0.40, 0.72, 0.92, 1]

    #if DEBUG
    private static let hold = DemoMode.value("-openingHold").flatMap { Double($0) }
    private var heldSince: Date?
    #endif

    init(_ kind: Kind, model: AppModel) {
        self.kind = kind
        self.model = model
        if kind == .quick { parts.removeLast(); message = "Opening your playlist" }   // the guide is never waited for then
    }

    /// Which rendered picture to show: 0 to 120 while loading, 120 to 146 after.
    var frame: Double { calm ? 120 : progress * 120 + min(1, leaving) * 26 }
    var zoom: Double { calm ? 1 : 1 + 1.9 * pow(Self.smooth(0.25, 1, leaving), 2) }
    var textOpacity: Double { 1 - Self.smooth(0.05, 0.4, leaving) }
    var red: Double { calm ? 0 : Self.smooth(0.62, 0.97, leaving) }
    var opacity: Double { calm ? 1 - Self.smooth(0, 0.4, leaving) : 1 - Self.smooth(0.68, 1.4, leaving) }

    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// Stops waiting; anything unfinished carries on loading behind the app.
    func leaveNow() { hurry = true }

    func retry() {
        failure = nil; stage = 0; stageSince = clock
        model?.retryLive()
    }

    /// Moves on by `dt` seconds. Called for every frame of the screen.
    func step(_ dt: Double) {
        guard let model else { return }
        let dt = min(dt, 0.05)
        clock += dt
        #if DEBUG
        // For pictures: stop at a given point (0 to 1 while loading, 1 to 2.4 while leaving).
        if let h = Self.hold, progress + leaving >= h {
            if kind != .intro { describe() }
            countUp()
            let since = heldSince ?? Date(); heldSince = since
            if Date().timeIntervalSince(since) > 3 {
                try? Data().write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("opening-held"))
            }
            return
        }
        #endif
        if model.player != nil { model.opening = nil; return }     // opened from a reminder
        if leaving > 0 {
            countUp()
            leaving += dt / (kind == .full ? 1.35 : 1.0)
            if leaving >= (calm ? 0.4 : 1.4) { model.opening = nil }
            return
        }
        let target = kind == .intro ? 1 : goal(model)
        let top: Double = kind == .full ? 0.42 : 1.15              // of the whole ring, per second
        if hurry { progress = min(1, progress + dt * 1.6) }
        else if target > progress { progress = min(target, progress + top * dt * min(1, (target - progress) / 0.05 + 0.12)) }
        if kind != .intro { describe() }
        countUp()
        let p = min(100, Int((progress * 100).rounded(.down)))
        if p != percent { percent = p }
        if !canLeave && kind != .intro && clock > 7 { canLeave = true }
        if progress >= 0.9999 {
            if percent != 100 { percent = 100 }
            if kind != .intro { message = "Ready" }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            leaving = 0.0001
        }
    }

    /// How far the loading has really got. Inside a list there's no telling how much is left, so the ring
    /// slows down towards the list's end and only passes it when the list has arrived.
    private func goal(_ model: AppModel) -> Double {
        while stage < 4 {
            var done = false
            switch stage {
            case 0:
                switch model.live {
                case .ready: settle(0, model.liveShown.value?.channels.count); done = true
                case .failed(let m): if failure != m { failure = m; canLeave = true }
                default: break
                }
            case 1:
                if case .idle = model.movies { model.ensureMovies() }
                switch model.movies {
                case .ready: settle(1, model.moviesShown.value?.movies.count); done = true
                case .failed: done = true
                default: break
                }
            case 2:
                if case .idle = model.series { model.ensureSeries() }
                switch model.series {
                case .ready: settle(2, model.seriesShown.value?.series.count); done = true
                case .failed: done = true
                default: break
                }
            default:
                switch model.epg {
                case .ready(let d):
                    let last = d.programmes.values.compactMap { $0.last?.stop }.max() ?? 0
                    let days = max(0, (last - nowMs() + Catchup.dayMs / 2) / Catchup.dayMs)
                    if days > 0, parts.count > 3 { parts[3].suffix = days == 1 ? " day" : " days"; settle(3, days) }
                    done = true
                case .failed: done = true
                // The guide can be very large. It carries on loading behind the app.
                default: done = kind == .quick || clock - stageSince > 6
                }
            }
            if !done { break }
            stage += 1
            stageSince = clock
        }
        if stage >= 4 { return 1 }
        let from = stage == 0 ? 0 : Self.ends[stage - 1]
        return from + (Self.ends[stage] - from) * 0.85 * (1 - exp(-(clock - stageSince) / 3.5))
    }

    /// The words and counts keep step with the ring, even when a list arrives sooner than the ring can turn.
    private func describe() {
        let words = ["Loading your channels", "Loading your movies", "Loading your series", kind == .quick ? "Almost ready" : "Getting the TV guide"]
        let band = Self.ends.firstIndex { progress < $0 } ?? 3
        let s = kind == .full && progress < 0.03 ? "Connecting to your provider" : words[band]
        if message != s { message = s }
        for i in parts.indices where parts[i].total != nil && parts[i].since == 0 && progress >= (i == 0 ? 0.05 : Self.ends[i - 1]) { parts[i].since = clock }
    }
    private func settle(_ i: Int, _ n: Int?) {
        guard parts.indices.contains(i), parts[i].total == nil, let n else { return }
        parts[i].total = n
    }
    private func countUp() {
        for i in parts.indices {
            guard let t = parts[i].total, parts[i].since > 0, parts[i].shown < t else { continue }
            parts[i].shown = max(1, Int((Double(t) * Self.smooth(-0.6, 0.8, clock - parts[i].since)).rounded()))
        }
    }
}

struct OpeningView: View {
    @ObservedObject var opening: Opening

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let wide = w > h
            let iris = wide ? min(h * 1.154, w * 0.56) : min(w * 1.28, h * 0.62)
            let k = wide ? min(1.7, min(w / 844, h / 390)) : min(1.6, min(w / 390, h / 844))
            let middle = wide ? CGPoint(x: w * 0.264, y: h / 2) : CGPoint(x: w / 2, y: h * 0.308)
            ZStack {
                Color.black
                IrisView(opening: opening)
                    .frame(width: iris, height: iris)
                    .scaleEffect(opening.zoom)
                    .position(middle)
                RadialGradient(colors: [Theme.hex(0xFF1A29, 0.05 + 0.16 * Double(opening.percent) / 100), .clear],
                               center: .init(x: middle.x / w, y: middle.y / h), startRadius: 0, endRadius: iris * 1.05)
                    .blendMode(.screen)
                Group {
                    if wide {
                        details(k, .leading)
                            .frame(width: w * 0.37, alignment: .leading)
                            .position(x: w * 0.566 + w * 0.185, y: h / 2)
                    } else {
                        details(k, .center)
                            .frame(width: min(w - 48, 420 * k))
                            .position(x: w / 2, y: h * 0.785)
                    }
                }
                .opacity(opening.textOpacity)
                Theme.hex(0x800C16).opacity(opening.red)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .opacity(opening.opacity)
        .contentShape(Rectangle())
        .statusBarHidden(opening.leaving < 0.9)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private func details(_ k: CGFloat, _ side: HorizontalAlignment) -> some View {
        if opening.kind == .intro {
            Wordmark(size: 40 * k)
        } else if let failure = opening.failure {
            VStack(alignment: side, spacing: 14) {
                Text("Couldn't load your playlist").font(.system(size: 21 * k, weight: .bold)).foregroundColor(.white)
                Text(failure).font(.system(size: 15 * k)).foregroundColor(Theme.muted).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Try again") { opening.retry() }.buttonStyle(PillButtonStyle(primary: true))
                    Button("Open the app") { opening.leaveNow() }.buttonStyle(PillButtonStyle())
                }
            }
            .multilineTextAlignment(side == .leading ? .leading : .center)
        } else {
            VStack(alignment: side, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6 * k) {
                    Text("\(opening.percent)").font(.system(size: 104 * k, weight: .thin)).monospacedDigit()
                    Text("%").font(.system(size: 40 * k, weight: .light))
                }
                .foregroundStyle(Theme.metalText)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(opening.percent) percent loaded")
                Text(opening.message).font(.system(size: 18 * k, weight: .semibold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
                if side == .leading {
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 14 * k) { counts(k) }
                        .padding(.top, 24 * k)
                } else {
                    HStack(alignment: .top) { counts(k) }.padding(.top, 34 * k)
                }
                Button("Carry on in the background") { opening.leaveNow() }
                    .font(.system(size: 14 * k, weight: .semibold)).foregroundColor(Theme.muted)
                    .frame(minHeight: 44)
                    .opacity(opening.canLeave && opening.percent < 100 ? 1 : 0)
                    .disabled(!opening.canLeave)
                    .padding(.top, 6)
            }
        }
    }

    private func counts(_ k: CGFloat) -> some View {
        ForEach(opening.parts.indices, id: \.self) { i in
            let p = opening.parts[i]
            VStack(alignment: .leading, spacing: 3) {
                Text(p.name).font(.system(size: 13 * k)).foregroundColor(Theme.muted)
                Text(p.total == nil || p.since == 0 ? "–" : p.shown.formatted() + p.suffix).font(.system(size: 19 * k, weight: .semibold)).monospacedDigit().foregroundColor(.white)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(p.total == nil || p.since == 0 ? 0.5 : 1)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Shows the rendered iris at exactly the point the loading has reached, blending between pictures.
struct IrisView: UIViewRepresentable {
    let opening: Opening
    func makeUIView(context: Context) -> IrisLayerView { IrisLayerView(opening) }
    func updateUIView(_ uiView: IrisLayerView, context: Context) {}
}

final class IrisLayerView: UIView {
    static let last = 146
    private let opening: Opening
    private let under = CALayer(), over = CALayer()
    private var link: CADisplayLink?
    private var time: CFTimeInterval = 0
    private var pictures: [Int: CGImage] = [:]
    private var loading: Set<Int> = []
    private let work = DispatchQueue(label: "riggy.iris", qos: .userInteractive)

    /// The display link keeps its target alive, so it gets this instead of the view.
    private final class Ticker: NSObject {
        weak var view: IrisLayerView?
        @objc func tick(_ l: CADisplayLink) { MainActor.assumeIsolated { view?.tick(l) } }
    }

    init(_ opening: Opening) {
        self.opening = opening
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for l in [under, over] { l.contentsGravity = .resizeAspect; layer.addSublayer(l) }
        over.opacity = 0
        if let first = Self.read(0) { pictures[0] = first; under.contents = first }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        under.frame = bounds; over.frame = bounds
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate(); link = nil
        guard window != nil else { return }
        let t = Ticker(); t.view = self
        time = 0
        link = CADisplayLink(target: t, selector: #selector(Ticker.tick(_:)))
        link?.add(to: .main, forMode: .common)
    }

    private func tick(_ l: CADisplayLink) {
        let dt = time == 0 ? 1.0 / 60 : l.timestamp - time
        time = l.timestamp
        opening.step(dt)
        let f = min(Double(Self.last), max(0, opening.frame))
        let i = Int(f)
        for n in i...min(Self.last, i + 8) { fetch(n) }
        for k in pictures.keys where k < i - 1 || k > i + 12 { pictures[k] = nil }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if let p = pictures[i] {
            under.contents = p
            if let q = pictures[i + 1] { over.contents = q; over.opacity = Float(f - Double(i)) } else { over.opacity = 0 }
        }
        CATransaction.commit()
    }

    private func fetch(_ n: Int) {
        guard pictures[n] == nil, !loading.contains(n) else { return }
        loading.insert(n)
        work.async { [weak self] in
            let p = Self.read(n)
            DispatchQueue.main.async { self?.loading.remove(n); self?.pictures[n] = p }
        }
    }

    nonisolated private static func read(_ n: Int) -> CGImage? {
        guard let path = Bundle.main.path(forResource: String(format: "iris-%03d", n), ofType: "jpg") else { return nil }
        return UIImage(contentsOfFile: path)?.preparingForDisplay()?.cgImage
    }
}
#endif
