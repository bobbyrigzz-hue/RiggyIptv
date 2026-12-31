import SwiftUI

// Why does it stop? Is it the internet, the provider, or somebody else who's watching? This finds out, and says it in plain words.

@MainActor final class ConnectionCheck: ObservableObject {
    enum Step: Int { case ready, line, provider, stream, done }
    @Published private(set) var step = Step.ready
    /// How fast it is at this moment, in bits a second.
    @Published private(set) var speed = 0.0
    /// What's known so far.
    @Published private(set) var found = Checkup()
    private var task: Task<Void, Never>?

    var runs: Bool { step != .ready && step != .done }

    func start(_ model: AppModel) {
        task?.cancel()
        task = Task { await run(model); if !Task.isCancelled { withAnimation(.easeOut(duration: 0.35)) { step = .done } } }
    }
    func stop() { task?.cancel(); task = nil; if runs { step = .ready; speed = 0 } }

    private func go(_ s: Step) { withAnimation(.easeOut(duration: 0.3)) { step = s }; speed = 0 }
    private func hears() -> @Sendable (Double) -> Void { { [weak self] v in Task { @MainActor in if self?.runs == true { self?.speed = v } } } }

    private func run(_ model: AppModel) async {
        let dl = DownloadManager.shared
        // Whoever has only one connection needs it for this. (The provider goes on counting ours for a little while.)
        let mine = model.player != nil || dl.isBusy || RiggyEngine.lately().ago < 60
        if model.player != nil { model.closePlayer() }
        dl.hold(true, by: self); defer { dl.hold(false, by: self) }
        var c = Checkup()
        c.device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        c.now = nowMs(); c.line = dl.lineKind; c.saving = dl.saves; c.vpn = VpnMonitor.current() == .active
        (c.stops, c.minutes, _) = RiggyEngine.lately()
        found = c
        guard c.line != .none else { return }
        // It's paid for by the byte there.
        let most = dl.costs ? 14_000_000 : 70_000_000

        go(.line)
        if let u = URL(string: "https://mensura.cdn-apple.com/api/v1/gm/large") {
            let t = await Prober.run(URLRequest(url: u), seconds: 4.5, most: most, onSpeed: hears())
            c.home = t.bits
        }
        if Task.isCancelled { return }
        found = c

        go(.provider)
        await asks(model, &c, mine: mine)
        if Task.isCancelled { return }
        found = c
        // Whoever is watching isn't to be disturbed.
        guard c.trouble == nil, c.verdict.title != "Your subscription has ended", !(c.allowed > 0 && c.others >= c.allowed) else { return }

        go(.stream)
        model.ensureMovies()
        for _ in 0..<24 where model.movies.value == nil && !model.movies.hasFailed { try? await Task.sleep(nanoseconds: 250_000_000) }
        // Some film or other. (If one isn't there any more it's another one.)
        for m in (model.moviesShown.value?.movies ?? []).prefix(400).shuffled().prefix(3) {
            let it = PlayItem(ref: m.ref, title: "", subtitle: "", image: "")
            guard let a = (try? model.resolveUrls(it))?.first(where: { XtreamUrls.hasScheme($0) && !DownloadManager.isStreamingOnly($0) }), let u = URL(string: a) else { continue }
            var r = URLRequest(url: u)
            r.setValue(m.ref.userAgent.ifBlank(Http.userAgent), forHTTPHeaderField: "User-Agent"); r.setValue("bytes=0-", forHTTPHeaderField: "Range")
            let t = await Prober.run(r, seconds: 6.5, most: most, onSpeed: hears())
            if Task.isCancelled { return }
            if let b = t.bits { c.provider = b; break }
            if [401, 403, 429].contains(t.code) || t.notice {
                // It lets nobody in at the moment: ours from before may still count, or somebody has just begun.
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                await asks(model, &c, mine: false)
                if c.allowed > 0, c.others >= c.allowed { break }
            }
        }
        found = c
    }

    /// Whether the provider's server is there, and what it says about the subscription.
    private func asks(_ model: AppModel, _ c: inout Checkup, mine: Bool) async {
        guard let p = model.activePlaylist else { c.alone = true; return }
        let from = Date()
        guard p.type == .xtream else {
            // A list from an address: whether that answers. One from a file: whether its first channel's server does.
            let first = model.live.value?.channels.first?.ref.directUrl ?? ""
            guard let u = URL(string: p.type == .m3uUrl ? p.source : first), u.scheme != nil else { c.alone = true; return }
            let t = await Prober.run(URLRequest(url: u), seconds: 0.5, most: 200_000)
            c.answer = t.first; c.trouble = t.first == nil ? .silent : [401, 403].contains(t.code) ? .login : t.code >= 400 ? .answered(t.code) : nil
            return
        }
        var r = URLRequest(url: URL(string: XtreamAccount(server: p.source, username: p.username, password: p.password).apiUrl()) ?? URL(fileURLWithPath: "/"))
        r.timeoutInterval = 14
        guard let (data, resp) = try? await Http.session.data(for: r) else { c.trouble = .silent; return }
        c.answer = Date().timeIntervalSince(from)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 200, info = (try? J.parse(String(decoding: data, as: UTF8.self)))?["user_info"]
        guard (200..<300).contains(code), let info, info.isObject else { c.trouble = [401, 403].contains(code) ? .login : .answered(code); return }
        if info["auth"].int(0) != 1 { c.trouble = .login; return }
        if ["banned", "disabled"].contains(info["status"].str.lowercased()) { c.trouble = .off; return }
        c.trouble = nil
        c.ends = info["exp_date"].int(0) * 1000; c.allowed = info["max_connections"].int(0)
        c.others = max(0, info["active_cons"].int(0) - (mine ? 1 : 0))
    }

    #if DEBUG
    func pretend(_ c: Checkup, _ s: Step, speed v: Double) { task?.cancel(); found = c; step = s; speed = v }
    #endif
}

struct CheckupScreen: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var check = ConnectionCheck()
    /// Something didn't play, and that's why somebody is here: it begins by itself.
    var atOnce = false
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        let low = height == .compact
        SoftScroll {
            VStack(spacing: 22) {
                if low {
                    HStack(alignment: .center, spacing: 30) { dial(220); VStack(alignment: .leading, spacing: 16) { words } }
                } else {
                    dial(272).padding(.top, 8)
                    words
                }
                if check.step != .ready { rows }
                Text("Your internet's speed is measured with a test file from Apple, and your provider's with the beginning of a movie.\(DownloadManager.shared.costs ? " You're on mobile data: it takes about 30 MB." : "")")
                    .font(.system(size: 13)).foregroundColor(Theme.dim).lineSpacing(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
            }
            .padding(.horizontal, Theme.pad).padding(.bottom, 40)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .navigationTitle("Check the connection").navigationBarTitleDisplayMode(.inline)
        .onAppear { if atOnce, check.step == .ready { check.start(model) } }
        .onDisappear { check.stop() }
        .onChange(of: check.step) { s in if s == .done { check.found.verdict.mark == .bad ? Knock.failed() : Knock.done() } }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .demoTap)) { n in
            var c = Checkup(home: 94e6, provider: 6.2e6, answer: 0.3, ends: nowMs() + 90 * 86_400_000, allowed: 2, others: 1, stops: 7, minutes: 34, now: nowMs())
            if n.object as? String == "checkup" { check.pretend(c, .stream, speed: 46e6) } else if n.object as? String == "checkupslow" { check.pretend(c, .done, speed: 0) }
            else if n.object as? String == "checkupfine" { c.provider = 61e6; c.stops = 0; check.pretend(c, .done, speed: 0) }
        }
        #endif
    }

    // MARK: the dial

    private func dial(_ size: CGFloat) -> some View {
        let done = check.step == .done, c = check.found
        return Dial(bits: done ? c.provider ?? c.home ?? 0 : check.speed, runs: check.runs, size: size,
                    label: check.step == .line ? "Your internet" : done && c.provider == nil && c.home != nil ? "Your internet" : "Your provider", empty: check.step == .ready || (done && c.provider == nil && c.home == nil) || check.step == .provider)
    }

    // MARK: what it means

    @ViewBuilder private var words: some View {
        switch check.step {
        case .ready:
            VStack(spacing: 18) {
                Text("Something stops or doesn't start? This finds out whether it's your internet, your provider or your subscription.").font(.system(size: 16)).foregroundColor(Theme.muted).lineSpacing(3).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                BigButton(icon: "waveform.path.ecg", title: "Start", detail: "about 15 seconds") { check.start(model) }
                if model.player != nil { Text("What's playing is stopped for it.").font(.system(size: 14)).foregroundColor(Theme.dim) }
            }
        case .done:
            let v = check.found.verdict
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 11) { MarkSign(mark: v.mark, size: 24); Text(v.title).font(.wide(19.5, .bold)).foregroundColor(.white).fixedSize(horizontal: false, vertical: true) }
                Text(v.text).font(.system(size: 16)).foregroundColor(Theme.muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                Button { check.start(model) } label: { Label("Check again", systemImage: "arrow.clockwise") }.buttonStyle(PillButtonStyle()).padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18).lacquer(22)
            .accessibilityElement(children: .contain)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        default:
            Text(check.step == .line ? "How fast your internet is…" : check.step == .provider ? "Whether your provider answers…" : "How fast your provider sends…")
                .font(.system(size: 17, weight: .semibold)).foregroundColor(.white).frame(minHeight: 40).id(check.step).transition(.opacity)
        }
    }

    private var rows: some View {
        let all = check.found.rows
        return VStack(spacing: 0) {
            ForEach(all) { r in
                HStack(spacing: 14) {
                    IconPlate(icon: r.icon)
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(r.title).font(.system(size: 15.5, weight: .medium)).foregroundColor(.white)
                        Text(r.detail).font(.system(size: 14)).monospacedDigit().foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    if let m = r.mark { MarkSign(mark: m, size: 17) }
                }
                .padding(.horizontal, 15).padding(.vertical, 11).frame(minHeight: 58)
                .accessibilityElement(children: .combine)
                .transition(.opacity)
                if r.id != all.last?.id { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 65) }
            }
        }
        .lacquer(20)
    }
}

/// Over whatever is there, when something didn't play.
struct CheckupSheet: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        NavigationStack {
            CheckupScreen(atOnce: true).screenBackground()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { model.checking = false }.fontWeight(.semibold) } }
        }
        .tint(Theme.accentBright).preferredColorScheme(.dark)
    }
}

private struct MarkSign: View {
    let mark: Checkup.Mark
    let size: CGFloat
    var body: some View {
        Image(systemName: mark == .good ? "checkmark.circle.fill" : mark == .fair ? "minus.circle.fill" : "exclamationmark.circle.fill").font(.system(size: size, weight: .semibold))
            .symbolRenderingMode(.palette).foregroundStyle(mark == .bad ? .white : .black.opacity(0.85), mark == .good ? Theme.ivory : mark == .fair ? Theme.amber : Theme.accentBright)
            .accessibilityLabel(mark == .good ? "Good" : mark == .fair ? "Fair" : "Bad")
    }
}

/// A gauge of black metal: red light runs along it as far as it's fast.
private struct Dial: View, Animatable {
    var bits: Double
    let runs: Bool
    let size: CGFloat
    let label: String
    let empty: Bool

    /// Small speeds matter more than large ones: SD, HD and 4K are well apart, and 200 Mbit/s is the end of it.
    static func place(_ bits: Double) -> Double { min(1, max(0, log10(1 + bits / 1e6) / log10(201))) }
    /// (The third is by how many degrees a word is moved, so that two of them have room between them.)
    private static let marks: [(String, Double, Double)] = [("SD", Checkup.sd, 0), ("HD", Checkup.hd, -6), ("Full HD", Checkup.fullHd, 2), ("4K", Checkup.fourK, 0)]
    private static let from = 0.125, all = 0.75

    var body: some View {
        let at = empty ? 0 : Self.place(bits), w = size * 0.052
        ZStack {
            // The metal it's set in.
            Circle().fill(RadialGradient(colors: [Theme.hex(0x1B1516), Theme.hex(0x0A0708)], center: .init(x: 0.5, y: 0.36), startRadius: 0, endRadius: size * 0.6))
            Circle().strokeBorder(AngularGradient(colors: [Theme.hex(0x5C5654), Theme.hex(0x1E1A1A), Theme.hex(0x8A8380), Theme.hex(0x1A1616), Theme.hex(0x4B4543), Theme.hex(0x1E1A1A), Theme.hex(0x5C5654)], center: .center), lineWidth: size * 0.022)
            Circle().strokeBorder(.white.opacity(0.10), lineWidth: 0.7).padding(size * 0.022)
            // The scale.
            ForEach(0..<41, id: \.self) { i in
                let f = Double(i) / 40, on = f <= at && !empty
                Capsule().fill(on ? Theme.hex(0xFF8A84) : .white.opacity(i % 10 == 0 ? 0.42 : 0.16)).frame(width: i % 10 == 0 ? 2 : 1.2, height: size * (i % 10 == 0 ? 0.034 : 0.022))
                    .offset(y: -size * 0.375).rotationEffect(.degrees(-135 + 270 * f))
            }
            Circle().trim(from: Self.from, to: Self.from + Self.all).stroke(.white.opacity(0.08), style: StrokeStyle(lineWidth: w, lineCap: .round)).rotationEffect(.degrees(90)).padding(size * 0.066)
            if at > 0.002 {
                Circle().trim(from: Self.from, to: Self.from + Self.all * at)
                    .stroke(AngularGradient(colors: [Theme.hex(0x7A0F1F), Theme.hex(0xD3142D), Theme.hex(0xFF5A60), Theme.hex(0xFFC2B8)], center: .center, startAngle: .degrees(45), endAngle: .degrees(45 + 270)), style: StrokeStyle(lineWidth: w, lineCap: .round))
                    .rotationEffect(.degrees(90)).padding(size * 0.066)
                    .shadow(color: Theme.accentBright.opacity(0.75), radius: size * 0.045)
            }
            // Where each kind of picture begins.
            ForEach(Self.marks, id: \.0) { name, need, nudge in
                let f = Self.place(need), a = (-225 + 270 * f + nudge) * .pi / 180
                Text(name).font(.system(size: size * 0.043, weight: .bold)).foregroundColor(!empty && bits >= need ? .white : Theme.dim)
                    .position(x: size / 2 + cos(a) * size * 0.285, y: size / 2 + sin(a) * size * 0.285)
            }
            VStack(spacing: size * 0.004) {
                Text(empty ? "–" : bits < 9.95e6 ? String(format: "%.1f", bits / 1e6) : "\(Int((bits / 1e6).rounded()))").font(.wide(size * 0.2, .bold)).monospacedDigit().foregroundStyle(Theme.metalText).lineLimit(1).minimumScaleFactor(0.6)
                Text("Mbit/s").font(.system(size: size * 0.052, weight: .semibold)).foregroundColor(Theme.muted)
                Text(label).font(.system(size: size * 0.049)).foregroundColor(Theme.dim).padding(.top, size * 0.02)
            }
            .frame(width: size * 0.5).offset(y: size * 0.045)
            if runs && empty { Spinner(size: size * 0.1).frame(width: size * 0.1, height: size * 0.1).offset(y: size * 0.33) }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.6), radius: 24, y: 14)
        .animation(.easeOut(duration: 0.3), value: bits)
        .accessibilityElement(children: .ignore).accessibilityLabel(empty ? "Nothing measured yet" : "\(label): \(Checkup.speed(bits))")
    }
}
