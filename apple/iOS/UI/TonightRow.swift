import SwiftUI

/// What's on this evening on somebody's own channels, one card after the other by the time it begins. A tap says more about it, and the bell reminds.
struct TonightRow: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var minute = Minute.shared
    /// The channels it's about, those that are watched most first.
    let refs: [MediaRef]
    @Binding var chosen: GuidePick?
    @State private var picks: [GuidePick] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // (It's always there, so that it can look what's on; without anything it takes no room.)
            if picks.count > 1 {
                Heading(text: "Tonight") { model.section = .guide }.padding(.horizontal, Theme.pad)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) { ForEach(picks, id: \.self) { TonightCard(pick: $0, chosen: $chosen).inRow() } }.padding(.horizontal, Theme.pad).padding(.vertical, 2)
                }
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { if $0.object as? String == "tonight" { chosen = picks.first } }
        #endif
        .task(id: "\(model.epgStamp)|\(minute.now / 300_000)|\(refs.map(\.key).joined(separator: ","))") { look() }
    }

    private var clock: Int {
        #if DEBUG
        // Pictures are taken at night too.
        if DemoMode.list != nil, Tonight.span(now: nowMs()) == nil, let d = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) { return Int(d.timeIntervalSince1970 * 1000) }
        #endif
        return nowMs()
    }

    private func look() {
        var found: [GuidePick] = []
        if let t = Tonight.span(now: clock), let guide = model.epg.value {
            let chans = refs.compactMap { model.channel(for: $0) }
            // Only the evening is read out of the guide, not all of its days.
            var known: [Int32: Bool] = [:]
            let lists = chans.map { c in model.epgMatch[c.id].map { guide.find($0, from: t.lowerBound, to: t.upperBound, known: &known) { _ in true } } ?? [] }
            found = Tonight.pick(lists, now: clock).map { GuidePick(channel: chans[$0.channel], programme: $0.programme) }
        }
        if found != picks { withAnimation(.easeOut(duration: picks.isEmpty ? 0 : 0.25)) { picks = found } }
    }
}

private struct TonightCard: View {
    @EnvironmentObject var model: AppModel
    let pick: GuidePick
    @Binding var chosen: GuidePick?

    var body: some View {
        let ch = pick.channel, p = pick.programme, bell = model.hasReminder(ch, p), clock = Fmt.clock(p.start, use24h: model.settings.use24h)
        ZStack(alignment: .topTrailing) {
            Button { Knock.light(); withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { chosen = pick } } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(clock).font(.wide(20, .bold)).monospacedDigit().foregroundStyle(Theme.metalText).lineLimit(1).frame(height: 30)
                    Spacer(minLength: 6)
                    Text(p.title).font(.system(size: 15.5, weight: .semibold)).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        LogoPlate(url: ch.logo, name: ch.name, size: 24)
                        ChannelName(name: ch.name, size: 13, weight: .medium, tags: 0)
                        Spacer(minLength: 4)
                        Text("\((p.stop - p.start) / 60_000) min").font(.system(size: 12.5)).monospacedDigit().foregroundColor(Theme.dim).lineLimit(1).fixedSize()
                    }
                    .padding(.top, 9)
                }
                .padding(.horizontal, 14).padding(.top, 11).padding(.bottom, 12)
                .frame(width: 244, height: 138, alignment: .leading)
                .background {
                    // Lit by the channel's own colours.
                    Theme.panel.overlay { SoftPicture(url: ch.logo).opacity(0.34) }
                        .overlay(LinearGradient(colors: [.black.opacity(0.18), .black.opacity(0.62)], startPoint: .topLeading, endPoint: .bottom))
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8))
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(CardButtonStyle())
            .accessibilityLabel("\(clock), \(p.title), \(Tidy.channel(ch.name).title)\(bell ? ", reminder set" : "")").accessibilityHint("Says more about it")
            Button { Knock.light(); model.toggleReminder(ch, p) } label: {
                Image(systemName: bell ? "bell.fill" : "bell").font(.system(size: 15, weight: .semibold)).foregroundColor(bell ? Theme.accentBright : .white.opacity(0.85))
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(bell ? "Remove the reminder for \(p.title)" : "Remind me of \(p.title)")
        }
    }
}
