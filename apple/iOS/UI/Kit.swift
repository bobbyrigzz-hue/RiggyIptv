import SwiftUI
import UIKit

// The pieces every page is made of. The look comes from the filmed objects: black lacquer, brushed metal,
// warm white, and one red light that means "chosen" or "on now".

extension Font {
    /// The wide lettering of titles, numbers and the clock.
    static func wide(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight).width(.expanded) }
}

/// Small knocks to go with a touch.
@MainActor enum Knock {
    private static let soft = UIImpactFeedbackGenerator(style: .soft), pick = UISelectionFeedbackGenerator(), note = UINotificationFeedbackGenerator()
    static func light() { soft.impactOccurred(intensity: 0.75) }
    static func chosen() { pick.selectionChanged() }
    static func done() { note.notificationOccurred(.success) }
    static func failed() { note.notificationOccurred(.warning) }
}

// MARK: materials

extension Theme {
    static let ivory = hex(0xF6F0EA)
    /// Lacquer: a little lighter at the top, where the light falls.
    static let lacquer = LinearGradient(colors: [hex(0x1D191B), hex(0x131011), hex(0x0E0C0D)], startPoint: .top, endPoint: .bottom)
    /// Dark red glass, for what's chosen.
    static let ruby = LinearGradient(colors: [hex(0x641320), hex(0x3A0C15), hex(0x22080D)], startPoint: .leading, endPoint: .trailing)
    static let rubyEdge = LinearGradient(stops: [.init(color: hex(0xFFD9D2, 0.42), location: 0), .init(color: hex(0xFF6B70, 0.16), location: 0.5), .init(color: hex(0xFFD9D2, 0.20), location: 1)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
    static let track = Color.white.opacity(0.13)
}

extension View {
    /// A black lacquer panel with a hairline of metal.
    func lacquer(_ radius: CGFloat = 18) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.lacquer))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8))
    }
    /// Real glass on iOS 26, frosted before that.
    @ViewBuilder func glass<S: InsettableShape>(_ shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(tint == nil ? Glass.regular.interactive() : Glass.regular.tint(tint).interactive(), in: shape)
        } else {
            background(shape.fill(.ultraThinMaterial)).background(shape.fill((tint ?? .black).opacity(0.35)))
                .overlay(shape.strokeBorder(Theme.metal, lineWidth: 0.8))
        }
    }
}

/// The red light beside what's chosen.
struct RedLight: View {
    var width: CGFloat = 3
    var body: some View {
        Capsule().fill(Theme.hex(0xFF5A60)).frame(width: width)
            .shadow(color: Theme.accentBright.opacity(0.95), radius: 5).shadow(color: Theme.accentBright.opacity(0.5), radius: 12)
    }
}

/// Behind what's chosen: dark red glass with the light on its edge.
struct Chosen: View {
    var radius: CGFloat = 12
    var light = true
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.ruby)
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.rubyEdge, lineWidth: 0.8))
            .overlay(alignment: .leading) { if light { RedLight().padding(.vertical, 11).padding(.leading, 1) } }
    }
}

/// How far through. Ivory, or red for what's on air here.
struct Meter: View {
    let value: Double
    var lit = false
    var height: CGFloat = 3
    var body: some View {
        Capsule().fill(Theme.track)
            .overlay { Part(value: min(1, max(0, value))).fill(lit ? Theme.accentBright : Theme.ivory.opacity(0.62)) }
            .frame(height: height)
    }

    /// How far it's filled, as one shape: rows by the dozen have one of these.
    private struct Part: Shape {
        var value: Double
        var animatableData: Double { get { value } set { value = newValue } }
        func path(in r: CGRect) -> Path { Capsule().path(in: CGRect(x: r.minX, y: r.minY, width: max(r.height, r.width * value), height: r.height)) }
    }
}

/// "4K", "HEVC": what kind of picture, in a fine frame.
struct Tag: View {
    let text: String
    var strong = false
    /// How much of a line it takes, with the gap in front of it.
    @MainActor static func room(_ t: String?) -> CGFloat { t.map { Tidy.width($0, 9.5, .bold) + 14 } ?? 0 }
    var body: some View {
        Text(text).font(.system(size: 9.5, weight: .bold)).foregroundColor(strong ? Theme.ivory : Theme.dim).lineLimit(1).fixedSize()
            .padding(.horizontal, 4).padding(.vertical, 1.5)
            .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(Color.white.opacity(strong ? 0.6 : 0.28), lineWidth: 0.8))
    }
}

/// Three bars that move while something plays. Drawn by the system, so they cost nothing to keep going.
struct PlayingBars: UIViewRepresentable {
    var color = UIColor(Theme.accentBright)
    func makeUIView(context: Context) -> BarsView { BarsView(color) }
    func updateUIView(_ v: BarsView, context: Context) {}

    final class BarsView: UIView {
        private var bars: [CALayer] = []
        init(_ c: UIColor) {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            for _ in 0..<3 { let l = CALayer(); l.backgroundColor = c.cgColor; l.cornerRadius = 1; l.anchorPoint = CGPoint(x: 0.5, y: 1); l.transform = CATransform3DMakeScale(1, 0.55, 1); layer.addSublayer(l); bars.append(l) }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() {
            super.layoutSubviews()
            let w = bounds.width / 4.2
            for (i, b) in bars.enumerated() {
                b.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height)
                b.position = CGPoint(x: w / 2 + CGFloat(i) * w * 1.6, y: bounds.height)
            }
            move()
        }
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { move() } }
        private func move() {
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            for (i, b) in bars.enumerated() where b.animation(forKey: "bars") == nil { b.add(BarsView.beats[i], forKey: "bars") }
        }

        private static let beats = [beat(0.35, 0.95, 0.5, 0.8, 1.05), beat(0.9, 0.4, 1.0, 0.45, 0.9), beat(0.5, 0.75, 0.3, 1.0, 1.2)]
        /// One bar's way up and down, once round. The heights go in one by one: handed over as a list chosen from
        /// several, the compiler keeps them only until the end of the line, and the app stops when they're let go.
        private static func beat(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ length: Double) -> CAKeyframeAnimation {
            let v = NSMutableArray()
            for x in [a, b, c, d, a] { v.add(NSNumber(value: x)) }
            let k = CAKeyframeAnimation(keyPath: "transform.scale.y")
            k.setValue(v, forKey: "values")
            k.calculationMode = .cubic
            k.duration = length; k.repeatCount = .infinity; k.isRemovedOnCompletion = false
            return k
        }
    }
}

/// A light that passes over what isn't there yet. The system moves it, so a busy start doesn't make it stutter.
struct Shimmer: UIViewRepresentable {
    func makeUIView(context: Context) -> ShimmerView { ShimmerView() }
    func updateUIView(_ v: ShimmerView, context: Context) {}
    final class ShimmerView: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        init() {
            super.init(frame: .zero)
            let g = layer as! CAGradientLayer
            let a = UIColor(white: 1, alpha: 0.055).cgColor, b = UIColor(white: 1, alpha: 0.13).cgColor
            g.colors = [a, b, a]; g.startPoint = CGPoint(x: 0, y: 0.4); g.endPoint = CGPoint(x: 1, y: 0.6); g.locations = [0, 0.5, 1]
        }
        required init?(coder: NSCoder) { fatalError() }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
            let m = CABasicAnimation(keyPath: "locations"); m.fromValue = [-1.0, -0.5, 0.0]; m.toValue = [1.0, 1.5, 2.0]
            m.duration = 1.5; m.repeatCount = .infinity; m.isRemovedOnCompletion = false
            layer.add(m, forKey: "shimmer")
        }
    }
}

// MARK: pages that scroll

/// What leaves a page at the top fades there, just under the title, instead of being cut off.
struct SoftEdge: View {
    static let height: CGFloat = 12
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.35), location: 0.45), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.height)
            Color.black
        }
        // (Not at the top: under the system's own bar there's nothing to be seen either.)
        .ignoresSafeArea(edges: [.horizontal, .bottom])
    }
}

extension View {
    /// For lists that keep their own margins: they begin a little higher up, and that part is for fading.
    func softTop() -> some View { mask(SoftEdge()).padding(.top, -SoftEdge.height) }
}

struct SoftScroll<V: View>: View {
    var bars = true
    @ViewBuilder let content: () -> V
    var body: some View {
        ScrollView(showsIndicators: bars) { content().padding(.top, SoftEdge.height) }.softTop()
    }
}

// MARK: names

/// Providers' names as they're shown, kept so a list doesn't take the same one apart again and again.
@MainActor enum Tidy {
    static var on = true { didSet { if on != oldValue { channels = [:]; groups = [:]; films = [:] } } }
    private static var channels: [String: NameParts] = [:], groups: [String: NameParts] = [:], films: [String: NameParts] = [:]
    private static func get(_ shelf: inout [String: NameParts], _ n: String, _ make: (String) -> NameParts) -> NameParts {
        if !on { return NameParts(title: n) }
        if let p = shelf[n] { return p }
        if shelf.count > 6000 { shelf.removeAll(keepingCapacity: true) }
        let p = make(n); shelf[n] = p
        return p
    }
    static func channel(_ n: String) -> NameParts { get(&channels, n, Names.channel) }
    /// How wide it is when it's set in one line, measured once.
    static func width(_ s: String, _ size: CGFloat, _ weight: Font.Weight) -> CGFloat {
        if let w = widths[size]?[s] { return w }
        if (widths[size]?.count ?? 0) > 6000 { widths[size] = [:] }
        let w = ceil((s as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight == .semibold ? .semibold : weight == .bold ? .bold : .medium)]).width)
        widths[size, default: [:]][s] = w
        return w
    }
    private static var widths: [CGFloat: [String: CGFloat]] = [:]
    static func group(_ n: String) -> NameParts { get(&groups, n, Names.category) }
    static func film(_ n: String) -> NameParts { get(&films, n, Names.film) }

    /// Two letters for a channel without a logo.
    static func monogram(_ title: String) -> String {
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard let a = words.first else { return "TV" }
        if words.count == 1 { return String(a.prefix(2)).uppercased() }
        return (String(a.prefix(1)) + String((words.last { $0.first?.isNumber == true } ?? words[1]).prefix(1))).uppercased()
    }
}

extension WatchEntry {
    /// A film by its name, an episode by its series' name and which one it is: "Signal Lost" and "S1 E4, Static".
    @MainActor var called: (title: String, detail: String) {
        guard ref.kind == .episode, let p = Kept.place(subtitle) else { return (Tidy.film(title).title, subtitle.plainFacts) }
        let own = Tidy.episode(title, of: p.series, number: p.number), which = "S\(p.season) E\(p.number)"
        return (p.series, own == "Episode \(p.number)" ? which : "\(which), \(own)")
    }
}

extension String {
    /// Older versions of the app joined facts with dots.
    var plainFacts: String { contains("  ·  ") ? replacingOccurrences(of: "  ·  ", with: ", ") : self }
}

/// A channel's name with the kind of picture beside it. A name that doesn't fit is set a little smaller, and then
/// loses its middle, not its end: the number is what tells SPORT 1 from SPORT 2.
struct ChannelName: View {
    let name: String
    var size: CGFloat = 15.5
    var weight: Font.Weight = .semibold
    var place = false
    var tags = 1
    /// Narrow lists give a long name ("SPORTS PREMIER LEAGUE") a second line, a little smaller, instead of cutting it.
    var lines = 1
    /// In a list: how much of the row's width everything else on it takes. Then it's known which size fits; otherwise each has to be tried out,
    /// which takes several times as long as the rest of the row.
    var taken: CGFloat = 0
    @Environment(\.rowWidth) private var row
    var body: some View {
        let p = Tidy.channel(name), room = row > 0 && taken > 0 ? row - taken - (tags == 1 ? Tag.room(p.mark) : 0) : 0
        HStack(spacing: 6) {
            Group {
                if lines == 1 { words(p, size).lineLimit(1).minimumScaleFactor(0.84) }
                else if room > 0 {
                    if Tidy.width(p.title, size, weight) <= room { words(p, size).lineLimit(1).minimumScaleFactor(0.9) }
                    else if Tidy.width(p.title, size * 0.92, weight) <= room { words(p, size * 0.92).lineLimit(1).minimumScaleFactor(0.9) }
                    else { two(p) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        words(p, size).lineLimit(1)
                        words(p, size * 0.92).lineLimit(1)
                        two(p)
                    }
                }
            }
            .truncationMode(Tidy.on ? .middle : .tail).allowsTightening(true).layoutPriority(1)
            ForEach(tags == 1 ? [p.mark].compactMap { $0 } : Array(p.tags.prefix(tags)), id: \.self) { Tag(text: $0) }
            if tags > 1 && !p.note.isEmpty { Text(p.note).font(.system(size: size - 2)).foregroundColor(Theme.dim).lineLimit(1) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
    }

    private func two(_ p: NameParts) -> some View { words(p, size * 0.875).lineLimit(lines).minimumScaleFactor(0.84).fixedSize(horizontal: false, vertical: true) }

    private func words(_ p: NameParts, _ s: CGFloat) -> Text {
        let title = Text(p.title).foregroundColor(.white).font(.system(size: s, weight: weight))
        return place && !p.place.isEmpty ? Text(p.place + "  ").foregroundColor(Theme.dim).font(.system(size: s - 2, weight: .medium)) + title : title
    }
}

/// The line under a channel's name in a narrow list: the kind of picture, then what's on. The name keeps its line to itself.
struct UnderName: View {
    let name: String
    let text: String
    var color = Theme.dim
    var body: some View {
        HStack(spacing: 6) {
            if let t = Tidy.channel(name).mark { Tag(text: t) }
            Text(text).font(.system(size: 12.5)).foregroundColor(color).lineLimit(1)
        }
    }
}

/// A favourite's heart, on the corner of the logo where there's no room for it beside the name.
struct HeartMark: View {
    var body: some View {
        Image(systemName: "heart.fill").font(.system(size: 8.5, weight: .bold)).foregroundColor(Theme.accentBright)
            .frame(width: 17, height: 17).background(Circle().fill(Theme.hex(0x0D0A0B)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
            .offset(x: 5, y: 5).accessibilityLabel("Favourite")
    }
}

/// A channel's logo on a small lacquer plate, or its letters when it has none.
struct LogoPlate: View {
    let url: String
    let name: String
    var size: CGFloat = 46
    var body: some View {
        let r = size * 0.24
        ZStack {
            RoundedRectangle(cornerRadius: r, style: .continuous).fill(Theme.hex(0x171416))
            if XtreamUrls.hasScheme(url) {
                FinishedPicture(url: url, fit: true, size: CGSize(width: size * 0.78, height: size * 0.78)) { letters }
            } else { letters }
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
        .accessibilityHidden(true)
    }
    private var letters: some View {
        Text(Tidy.monogram(Tidy.channel(name).title)).font(.wide(size * 0.30, .bold)).foregroundStyle(Theme.metalText).lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// The round flags, each a small picture that's read when it's first needed, at exactly the size it's shown in.
@MainActor enum FlagPicture {
    private static let kept: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 300; return c }()
    static func of(_ iso: String, _ size: CGFloat) -> UIImage? {
        let side = (size * UIScreen.main.scale).rounded(), key = "\(iso)|\(Int(side))" as NSString
        if let i = kept.object(forKey: key) { return i }
        guard let path = Bundle.main.path(forResource: "flag-" + iso.lowercased(), ofType: "png"), let whole = UIImage(contentsOfFile: path) else { return nil }
        let i = whole.preparingThumbnail(of: CGSize(width: side, height: side)) ?? whole
        kept.setObject(i, forKey: key)
        return i
    }
}

/// A country's flag as a small round pin, or its code for regions.
struct PlacePin: View {
    let place: String
    var size: CGFloat = 18
    var body: some View {
        Group {
            if let iso = Names.iso(place), let i = FlagPicture.of(iso, size) {
                Image(uiImage: i).resizable().frame(width: size, height: size)
            } else {
                Text(short).font(.system(size: size * 0.40, weight: .heavy)).foregroundColor(Theme.ivory).frame(width: size, height: size).background(Circle().fill(Theme.panel2))
            }
        }
        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
        .accessibilityHidden(true)
    }
    /// Three letters at most: "LAT", and "YU" for "EX-YU".
    private var short: String { String((place.split(separator: "-").last.map(String.init) ?? place).prefix(3)) }
}

// MARK: words on the page

/// The heading of a part of a page, with a way to all of it.
struct Heading: View {
    let text: String
    var detail = ""
    var more: (() -> Void)?
    /// What the button at its end says, and the sign beside it.
    var says = "See all", sign = "chevron.right"
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).font(.wide(16, .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { Text(detail).font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim) }
            Spacer(minLength: 8)
            if let more {
                Button(action: more) {
                    HStack(spacing: 4) { Text(says); Image(systemName: sign).font(.system(size: 10, weight: .bold)) }
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.dim).frame(minHeight: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Year, length, kind of film…: a quiet line of facts instead of coloured labels.
struct Facts: View {
    var rating = ""
    let items: [String]
    var age = ""
    var tags: [String] = []
    var body: some View {
        let stars = Double(rating).flatMap { $0 > 0 ? String(format: "%.1f", $0) : nil }
        HStack(spacing: 11) {
            if let stars {
                HStack(spacing: 3) { Image(systemName: "star.fill").font(.system(size: 11)); Text(stars).font(.wide(13, .bold)) }.foregroundStyle(Theme.metalText)
                    .accessibilityElement(children: .ignore).accessibilityLabel("Rated \(stars)")
            }
            ForEach(Array(items.filter { !$0.isBlank }.enumerated()), id: \.offset) { Text($0.element) }
            if !age.isBlank { Tag(text: age, strong: true) }
            ForEach(tags, id: \.self) { Tag(text: $0, strong: true) }
        }
        .font(.system(size: 14, weight: .medium)).foregroundColor(Theme.muted).lineLimit(1)
    }
}

// MARK: buttons

extension View {
    /// An icon that changes into another one instead of being swapped for it.
    @ViewBuilder func morphs(_ icon: String) -> some View {
        if #available(iOS 17, *) { contentTransition(.symbolEffect(.replace)).animation(.snappy(duration: 0.26), value: icon) } else { self }
    }
}

/// The round buttons over a picture.
struct RoundGlass: View {
    let icon: String
    let label: String
    var size: CGFloat = 44
    var on = false
    let action: () -> Void
    var body: some View {
        Button { Knock.light(); action() } label: {
            Image(systemName: icon).font(.system(size: size * 0.39, weight: .semibold)).foregroundColor(on ? Theme.accentBright : .white).morphs(icon)
                .frame(width: size, height: size).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle())
        .accessibilityLabel(label)
    }
}

/// An icon with its word below, for the things you can do with a film.
struct ActionButton: View {
    let icon: String
    let label: String
    var on = false
    var progress: Double?
    var note = ""
    let action: () -> Void
    var body: some View {
        Button { Knock.light(); action() } label: { ActionFace(icon: icon, label: label, on: on, progress: progress, note: note) }
            .buttonStyle(CardButtonStyle())
    }
}
/// What such a button looks like, for menus too.
struct ActionFace: View {
    let icon: String
    let label: String
    var on = false
    var progress: Double?
    /// A word where the icon would be: "4K".
    var word = ""
    /// Something about it, below its name: "3.5 GB".
    var note = ""
    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                if let progress { DownloadRing(progress: progress).scaleEffect(1.15) }
                else if !word.isEmpty { Text(word).font(.wide(16.5, .bold)).foregroundColor(.white).lineLimit(1) }
                else { Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundColor(on ? Theme.accentBright : .white).morphs(icon) }
            }
            .frame(height: 26)
            VStack(spacing: 1.5) {
                Text(label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                if !note.isEmpty { Text(note).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundColor(Theme.dim).lineLimit(1).minimumScaleFactor(0.8) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .top).contentShape(Rectangle())
    }
}

/// The one big button of a page.
struct BigButton: View {
    let icon: String
    let title: String
    var detail = ""
    /// How much has been seen already, along the foot of the button.
    var progress: Double = 0
    let action: () -> Void
    var body: some View {
        Button { Knock.light(); action() } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 17, weight: .bold))
                Text(title).font(.system(size: 17, weight: .bold))
                if !detail.isEmpty { Text(detail).font(.system(size: 14, weight: .medium)).opacity(0.85) }
            }
            .foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RedLacquer(radius: 15))
            .overlay(alignment: .bottom) {
                if progress > 0 { Meter(value: progress, height: 3).colorMultiply(.white).padding(.horizontal, 16).padding(.bottom, 6) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
    }
}

/// Red lacquer, lit from above.
struct RedLacquer: View {
    var radius: CGFloat = 22
    var glow = true
    var body: some View {
        let s = RoundedRectangle(cornerRadius: radius, style: .continuous)
        s.fill(LinearGradient(colors: [Theme.hex(0xF1344A), Theme.hex(0xD5162F), Theme.hex(0xB01027)], startPoint: .top, endPoint: .bottom))
            .overlay(s.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06), .black.opacity(0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
            .shadow(color: Theme.accent.opacity(glow ? 0.38 : 0), radius: 14, y: 5)
    }
}

// MARK: empty pages

/// A page with nothing in it yet: the section's own filmed object, and what to do.
struct EmptyScene: View {
    let art: String
    let title: String
    var text = ""
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.verticalSizeClass) private var height
    var body: some View {
        let low = height == .compact
        let words = VStack(spacing: 10) {
            Text(title).font(.wide(20, .bold)).foregroundColor(.white).multilineTextAlignment(.center)
            if !text.isEmpty { Text(text).font(.system(size: 16)).foregroundColor(Theme.muted).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: 420) }
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(PillButtonStyle(primary: true)).padding(.top, 8) }
        }
        Group {
            if low { HStack(spacing: 10) { picture(190); words } } else {
                // Where something is playing above it there's less room.
                ViewThatFits(in: .vertical) {
                    VStack(spacing: 0) { picture(250); words.offset(y: -14) }
                    VStack(spacing: 0) { picture(150); words.offset(y: -8) }
                    words
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func picture(_ s: CGFloat) -> some View {
        LivingPicture(name: art).frame(width: s, height: s)
            .mask(RadialGradient(stops: [.init(color: .black, location: 0.42), .init(color: .black.opacity(0.55), location: 0.72), .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: s * 0.52))
            .accessibilityHidden(true)
    }
}
