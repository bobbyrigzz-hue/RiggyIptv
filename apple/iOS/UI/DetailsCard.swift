import SwiftUI

/// What's playing, in figures: how it's sent, how fast it comes in, how much of it is in store. It stays until it's put away.
struct DetailsCard: View {
    @ObservedObject var c: PlayerController
    let close: () -> Void
    @State private var rows: [Row] = []
    /// What the phone counted since this page was opened, and what it said then.
    @State private var shown: (given: Int, dropped: Int)?
    @State private var first: (given: Int, dropped: Int)?
    private struct Row: Identifiable { let id: String; let value: String }

    init(c: PlayerController, close: @escaping () -> Void) { self.c = c; self.close = close }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows) { r in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(r.id).foregroundColor(Theme.dim).frame(width: 82, alignment: .leading)
                    Text(r.value).fontWeight(.medium).foregroundColor(.white).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.system(size: 13)).monospacedDigit()
        .padding(.leading, 15).padding(.trailing, 76).padding(.vertical, 12)
        .frame(maxWidth: 372, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.hex(0x0D0809, 0.80)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8))
        .allowsHitTesting(false)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {
                CopyReport { copied in
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 13, weight: .semibold)).foregroundColor(copied ? .white : Theme.muted).frame(width: 38, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.muted).frame(width: 38, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Hide details")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .opacity(rows.isEmpty ? 0 : 1)
        .task(id: c.current?.id) { await watch() }
    }

    /// Reads it once a second.
    private func watch() async {
        var came: [(at: Date, bytes: Int)] = []
        shown = nil; first = nil
        while !Task.isCancelled {
            c.riggy.countPictures { given, dropped in
                if first == nil { first = (given, dropped) }
                if let f = first { shown = (given - f.given, dropped - f.dropped) }
            }
            var out: [Row] = []
            // A number and its unit stay on one line.
            func add(_ name: String, _ value: String) { if !value.isEmpty { out.append(Row(id: name, value: value.replacingOccurrences(of: " dB", with: "\u{00A0}dB").replacingOccurrences(of: " a second", with: "\u{00A0}a\u{00A0}second"))) } }
            if c.canEven {
                if let f = c.riggy.facts {
                    // Opened anew: counted from nothing again.
                    if let last = came.last, f.bytes < last.bytes { came = [] }
                    came.append((Date(), f.bytes)); if came.count > 11 { came.removeFirst() }
                    add("Picture", Details.picture(width: f.width, height: f.height, interlaced: f.interlaced, perSecond: f.perSecond, codec: f.picture))
                    var sound = [Details.sound(codec: f.sound, channels: f.channels, hz: f.hz)]
                    if let l = f.louder { sound.append(Details.evened(l)) }
                    if c.soundLater != 0 { sound.append(AppSettings.lipsText(c.soundLater)) }
                    add("Sound", sound.filter { !$0.isEmpty }.joined(separator: ", "))
                    add("Sent as", [Details.sentAs(f.format), Weight.words(f.whole)].filter { !$0.isEmpty }.joined(separator: ", "))
                    if f.slow { add("Coming in at", Details.tooSlow(comes: f.comes, needs: f.needs)) }
                    else if came.count > 2, let a = came.first, let b = came.last { add("Coming in at", Details.megabits(bytes: b.bytes - a.bytes, seconds: b.at.timeIntervalSince(a.at))) }
                    let left = Int(f.inStore), device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
                    add("In store", left == 1 ? "1 second" : "\(left) seconds")
                    if !f.picture.isEmpty { add("Made by", (f.byPhone ? "The \(device)'s video chip" : "The app itself") + (f.each > 0.0005 ? ", \(Int((f.each * 1000).rounded(.up)))\u{00A0}ms each" : "")) }
                    if f.stops > 0 { add("Had to wait", f.stops == 1 ? "Once in the last 90 seconds" : "\(f.stops) times in the last 90 seconds") }
                    if f.woken > 0 { add("Stood still", f.woken == 1 ? "Once" : "\(f.woken) times") }
                    add("Damaged", Details.damaged(sound: f.damagedSound, pictures: f.damagedPictures))
                    if let s = shown, s.given > 100 { add("Not shown", "\(max(0, s.dropped)) of the last \(s.given) pictures") }
                    if f.skipped > 0 { add("Left out", "\(f.skipped) \(f.skipped == 1 ? "picture" : "pictures")") }
                }
            } else {
                add("Picture", Details.picture(width: Int(c.videoSize.width), height: Int(c.videoSize.height), interlaced: false, perSecond: 0, codec: ""))
                add("Player", c.usingAV ? "Apple's" : "Standard")
            }
            if c.rate != 1 { add("Speed", "\(c.rate.formatted())×") }
            rows = out
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}

/// The sound a little sooner or later, until words and lips are together. While it's open each press is seen at once.
struct LipsCard: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    let done: () -> Void
    @State private var everything = false

    init(c: PlayerController, done: @escaping () -> Void) { self.c = c; self.done = done }

    var body: some View {
        let sum = c.soundLater
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                RoundGlass(icon: "minus", label: "Sound 50 milliseconds sooner", size: 50) { c.moveSound(by: -50, everything: everything) }
                Text("Sound " + AppSettings.lipsText(sum)).font(.wide(17, .bold)).monospacedDigit().foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                RoundGlass(icon: "plus", label: "Sound 50 milliseconds later", size: 50) { c.moveSound(by: 50, everything: everything) }
            }
            Text("You hear it before the lips move: tap +. After they've moved: tap −.").font(.system(size: 13.5)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
            Segments(options: [(false, only), (true, "For everything")], chosen: everything) { everything = $0 }
            Button("Done", action: done).buttonStyle(PillButtonStyle(primary: true))
        }
        .padding(18)
        .frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.hex(0x0D0809, 0.86)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.9))
        .padding(.horizontal, 16)
        .onAppear { c.riggy.close = true }
        .onDisappear { c.riggy.close = false }
    }

    private var only: String {
        switch c.current?.ref.kind ?? .live {
        case .movie: return "Only this film"
        case .episode, .series: return "Only this series"
        default: return "Only this channel"
        }
    }
}
