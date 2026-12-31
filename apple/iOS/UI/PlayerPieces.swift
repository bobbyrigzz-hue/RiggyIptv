import SwiftUI
import UIKit

// What lies over the picture while you watch.

/// Something is coming: a ring of light going round. The system turns it, so it stays smooth while a stream starts.
struct Spinner: UIViewRepresentable {
    var size: CGFloat = 50
    func makeUIView(context: Context) -> SpinnerView { SpinnerView(size) }
    func updateUIView(_ v: SpinnerView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SpinnerView, context: Context) -> CGSize? { CGSize(width: size, height: size) }

    final class SpinnerView: UIView {
        private let ring = CAGradientLayer(), shape = CAShapeLayer(), dot = CALayer(), turning = CALayer(), size: CGFloat
        init(_ s: CGFloat) {
            size = s
            super.init(frame: CGRect(x: 0, y: 0, width: s, height: s))
            isUserInteractionEnabled = false
            let w = max(2.5, s * 0.06), r = CGRect(x: 0, y: 0, width: s, height: s)
            ring.type = .conic; ring.frame = r
            ring.startPoint = CGPoint(x: 0.5, y: 0.5); ring.endPoint = CGPoint(x: 0.5, y: 0)
            ring.colors = [UIColor(white: 1, alpha: 0).cgColor, UIColor(white: 1, alpha: 0.05).cgColor, UIColor(Theme.ivory).cgColor]; ring.locations = [0, 0.35, 1]
            shape.path = UIBezierPath(ovalIn: r.insetBy(dx: w, dy: w)).cgPath
            shape.fillColor = nil; shape.strokeColor = UIColor.white.cgColor; shape.lineWidth = w
            ring.mask = shape
            dot.frame = CGRect(x: s / 2 - w * 0.95, y: w - w * 0.95, width: w * 1.9, height: w * 1.9); dot.cornerRadius = w * 0.95
            dot.backgroundColor = UIColor(Theme.hex(0xFF5A60)).cgColor
            dot.shadowColor = UIColor(Theme.accentBright).cgColor; dot.shadowOpacity = 1; dot.shadowRadius = 6; dot.shadowOffset = .zero
            turning.frame = r; turning.addSublayer(ring); turning.addSublayer(dot)
            layer.addSublayer(turning)
            layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.5; layer.shadowRadius = 8; layer.shadowOffset = .zero
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() { super.layoutSubviews(); CATransaction.begin(); CATransaction.setDisableActions(true); turning.position = CGPoint(x: bounds.midX, y: bounds.midY); CATransaction.commit() }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            let a = CABasicAnimation(keyPath: "transform.rotation.z"); a.fromValue = 0; a.toValue = Double.pi * 2; a.duration = 1.0; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
            turning.add(a, forKey: "turn")
        }
    }
}

/// How far through a film, to drag to any other place. It grows under the finger and says where you'd land.
struct Scrubber: View {
    let position: Int
    let length: Int
    /// 0…1 while dragging, nil otherwise.
    @Binding var scrub: Double?
    let began: () -> Void
    let ended: (Double) -> Void
    @State private var from = 0.0

    var body: some View {
        let at = scrub ?? (length > 0 ? min(1, max(0, Double(position) / Double(length))) : 0)
        let there = Int(at * Double(length)), held = scrub != nil
        VStack(spacing: 5) {
            GeometryReader { g in
                let w = g.size.width, h: CGFloat = held ? 11 : 5, mark = w * CGFloat(at)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.26)).frame(height: h)
                    Capsule().fill(held ? AnyShapeStyle(Theme.hex(0xFF5A60)) : AnyShapeStyle(Theme.ivory)).frame(width: max(h, mark), height: h)
                        .shadow(color: held ? Theme.accentBright.opacity(0.9) : .clear, radius: 8)
                }
                .frame(maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    if held {
                        Text(Fmt.duration(there)).font(.wide(17, .bold)).monospacedDigit().foregroundColor(.white)
                            .padding(.horizontal, 14).frame(height: 38).glass(Capsule(), tint: Theme.hex(0x141011, 0.6))
                            .fixedSize()
                            .alignmentGuide(.leading) { d in -min(max(0, mark - d.width / 2), w - d.width) }
                            .offset(y: -42)
                            .transition(.scale(scale: 0.7, anchor: .bottom).combined(with: .opacity))
                    }
                }
                .contentShape(Rectangle().inset(by: -8))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if scrub == nil {
                            from = length > 0 ? Double(position) / Double(length) : 0
                            // A touch far from the mark goes there; one near it picks it up.
                            if abs(v.startLocation.x - w * CGFloat(from)) > 36 { from = Double(v.startLocation.x / max(1, w)) }
                            Knock.chosen(); began()
                        }
                        let to = min(1, max(0, from + Double(v.translation.width / max(1, w))))
                        withAnimation(.easeOut(duration: 0.12)) { scrub = to }
                    }
                    .onEnded { _ in if let s = scrub { Knock.light(); ended(s) } })
            }
            .frame(height: 30)
            HStack {
                Text(Fmt.duration(there))
                Spacer()
                Text("-" + Fmt.duration(max(0, length - there)))
            }
            .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundColor(Theme.muted)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: held)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position").accessibilityValue("\(Fmt.duration(there)) of \(Fmt.duration(length))")
        .accessibilityAdjustableAction { d in ended(min(1, max(0, at + (d == .increment ? 0.05 : -0.05)))) }
    }
}

/// A button with a word, on glass.
struct GlassPill: View {
    let icon: String
    let title: String
    var primary = false
    var on = false
    /// Where there's no room for the word.
    var iconOnly = false
    let action: () -> Void
    var body: some View {
        Button { Knock.light(); action() } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: iconOnly ? 17 : 14.5, weight: .semibold)).foregroundColor(on ? Theme.accentBright : .white).morphs(icon)
                if !iconOnly { Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white) }
            }
            .lineLimit(1).fixedSize().padding(.horizontal, iconOnly ? 0 : 17).frame(width: iconOnly ? 44 : nil, height: 44)
            .background { if primary { RedLacquer(radius: 22, glow: false) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(GlassUnless(solid: primary))
        .accessibilityLabel(title)
    }
    private struct GlassUnless: ViewModifier {
        let solid: Bool
        func body(content: Content) -> some View { if solid { content } else { content.glass(Capsule()) } }
    }
}

/// "4K", "HD": what's really arriving, going by the picture itself.
func pictureTag(_ s: CGSize) -> String {
    let w = max(s.width, s.height * 16 / 9)
    return w <= 0 ? "" : w >= 7000 ? "8K" : w >= 3200 ? "4K" : w >= 2400 ? "QHD" : w >= 1800 ? "FHD" : w >= 1200 ? "HD" : "SD"
}

/// Categories and channels down the left side of the player, like most IPTV players:
/// pick a category, then a channel, without leaving the picture.
struct ChannelPanel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    @StateObject private var shelf = Shelf<Channel>()
    @ObservedObject private var minute = Minute.shared
    let onClose: () -> Void
    @State private var group = AppModel.all
    @State private var ready = false

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > g.size.height
            let w = min(g.size.width * 0.93, wide ? 640 : 520)
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    if ready {
                        CategoryRail(groups: model.liveGroupsForPanel, extra: [AppModel.favouritesGroup], selected: $group, section: .live, width: wide ? 196 : 112)
                        list
                    }
                }
                .frame(width: w)
                .background { Rectangle().fill(.ultraThinMaterial).overlay(Theme.hex(0x080607, 0.78)).ignoresSafeArea() }
                .overlay(alignment: .trailing) { Rectangle().fill(Theme.metal).frame(width: 0.8).ignoresSafeArea() }
                Color.black.opacity(0.28).ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: onClose)
                    .accessibilityLabel("Close the list").accessibilityAddTraits(.isButton)
            }
        }
        .onAppear {
            guard !ready else { return }
            // The category it was chosen from, or else its own.
            if let ref = c.current?.ref, let ch = model.channel(for: ref) {
                let there = Set(model.liveGroupsForPanel)
                if model.lastGroup[.live] == AppModel.favouritesGroup, model.isFavourite(ref) { group = AppModel.favouritesGroup }
                else if let g = model.lastGroup[.live], ch.isIn(g), there.contains(g) { group = g } else if there.contains(ch.group) { group = ch.group }
            }
            ready = true
            fill()
        }
        .onChange(of: group) { _ in fill() }
        .gesture(DragGesture(minimumDistance: 30).onEnded { if $0.translation.width < -60 && abs($0.translation.height) < 60 { onClose() } })
    }

    private func fill() {
        guard let lib = model.liveShown.value else { return }
        model.fill(shelf, lib, group, model.channelListKey(lib, group))
    }

    @ViewBuilder private var list: some View {
        let items = shelf.items, playing = c.current?.ref
        if shelf.key.isEmpty {
            LoadingView()
        } else if items.isEmpty {
            Text(group == AppModel.favouritesGroup ? "No favourite channels yet." : "No channels in this category.").font(.system(size: 14)).foregroundColor(Theme.dim).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            BigList(count: items.count, stamp: shelf.key, pulse: "\(playing?.id ?? "")|\(model.rowPulse(minute.now))", height: 60, tall: { Names.isHeading(items[$0].name) ? 42 : nil },
                    go: { items.firstIndex { $0.ref.id == playing?.id } }, goKey: shelf.key, insets: UIEdgeInsets(top: 6 + SoftEdge.height, left: 0, bottom: 20, right: 0)) { i in
                if i < items.count { row(items[i], items, on: items[i].ref.id == playing?.id) }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .softTop()
        }
    }

    @ViewBuilder private func row(_ ch: Channel, _ items: [Channel], on: Bool) -> some View {
        if Names.isHeading(ch.name) {
            ChannelLine(model: model, channel: ch, context: [])
        } else {
            let now = model.nowNext(ch).0
            Button {
                Knock.light()
                let near = model.around(ch, in: items)
                c.playFromList(model.panelItems(near.list), index: near.index)
                onClose()
            } label: {
                HStack(spacing: 11) {
                    LogoPlate(url: ch.logo, name: ch.name, size: 42)
                    VStack(alignment: .leading, spacing: 3.5) {
                        ChannelName(name: ch.name, size: 15, tags: 0, lines: 2, taken: 83 + (on ? 26 : 0))
                        UnderName(name: ch.name, text: now?.title ?? Tidy.channel(ch.name).note.ifBlank(Tidy.group(ch.group).title), color: on ? Theme.muted : Theme.dim)
                        if let now { Meter(value: now.progress(at: nowMs()), lit: on, height: 2.5) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if on { PlayingBars().frame(width: 15, height: 14) }
                }
                .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { if on { Chosen(radius: 13) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            .padding(.horizontal, 5).padding(.vertical, 1)
        }
    }
}
