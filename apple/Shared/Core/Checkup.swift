import Foundation

/// What a check of the connection found, and what that means: in words that anybody understands, and with who can do something about it.
struct Checkup: Equatable {
    enum Line { case none, wifi, mobile, cable }
    enum Mark { case good, fair, bad }
    /// Why the provider doesn't let anybody in.
    enum Trouble: Equatable { case silent, login, off, answered(Int) }

    var line = Line.wifi, saving = false, vpn = false
    /// How much comes in from the internet, and from the provider: in bits a second, nil if it couldn't be measured.
    var home: Double?, provider: Double?
    /// How long the provider's server took to answer, in seconds.
    var answer: Double?
    var trouble: Trouble?
    /// When the subscription ends (ms since 1970, 0 if nobody says so), how many connections it has, and how many of them others are using.
    var ends = 0, allowed = 0, others = 0
    /// How often what was watched last had to wait, and for how many minutes it was on.
    var stops = 0, minutes = 0
    var now = 0
    var device = "iPhone"
    /// There's no playlist yet, or none with a server of its own.
    var alone = false

    /// What a picture needs, with something to spare: channels aren't sent evenly.
    static let fourK = 32e6, fullHd = 12e6, hd = 7e6, sd = 2.5e6
    static func enough(_ bits: Double) -> String {
        bits >= fourK ? "enough for 4K" : bits >= fullHd ? "enough for Full HD, not for 4K" : bits >= hd ? "enough for HD" : bits >= sd ? "enough for SD only" : "too slow to watch"
    }
    static func mark(_ bits: Double) -> Mark { bits >= fourK ? .good : bits >= hd ? .fair : .bad }
    static func speed(_ bits: Double) -> String { bits < 9.95e6 ? String(format: "%.1f Mbit/s", bits / 1e6) : "\(Int((bits / 1e6).rounded())) Mbit/s" }

    private var ended: Bool { ends > 0 && ends < now }
    private var taken: Bool { allowed > 0 && others >= allowed }
    private var place: String { line == .wifi ? "Wi-Fi" : line == .mobile ? "Mobile data" : line == .cable ? "Cable" : "No internet" }

    struct Verdict: Equatable { var mark: Mark, title: String, text: String }
    var verdict: Verdict {
        if line == .none { return .init(mark: .bad, title: "This \(device) is offline", text: "Turn on Wi-Fi or mobile data, and check that flight mode is off.") }
        switch trouble {
        case .silent:
            // (Where even the rest of the internet says nothing it isn't the provider.)
            guard let home, home > 1e6 else { return .init(mark: .bad, title: "Your internet doesn't answer", text: line == .wifi ? "The \(device) is on Wi-Fi, but nothing comes in. Turn your router off and on, or try mobile data." : "You're connected, but nothing comes in. Try again somewhere else, or on Wi-Fi.") }
            return .init(mark: .bad, title: "Your provider doesn't answer", text: "Your internet is fine, so it's on their side. Try again later, or ask them whether their address has changed." + (vpn ? " Try it without your VPN too: some providers don't let one in." : ""))
        case .login: return .init(mark: .bad, title: "Your provider doesn't know this login", text: "Check the user name and password in Settings, Playlists. If they're right, ask your provider.")
        case .off: return .init(mark: .bad, title: "Your provider has turned this login off", text: "Only they can turn it on again.")
        case .answered(let code): return .init(mark: .bad, title: "Your provider's server has a problem", text: "It answered with the error \(code). Your internet is fine. Try again later." + (vpn ? " Try it without your VPN too." : ""))
        case nil: break
        }
        if ended { return .init(mark: .bad, title: "Your subscription has ended", text: "It was valid until \(Self.day(ends)). Your provider can renew it.") }
        if taken {
            return .init(mark: .bad, title: "Somebody else is watching", text: (allowed == 1 ? "Your subscription has one connection, and it's in use" : "Your subscription has \(allowed) connections, and they're all in use") + " on another phone, TV or app. Stop it there and wait a minute. If nobody is watching, your provider can close it.")
        }
        guard let provider else {
            if let home, home < Self.hd { return slowLine(home) }
            if alone { return .init(mark: home == nil ? .fair : .good, title: home == nil ? "Nothing could be measured" : "Your internet is fine", text: home.map { "It brings \(Self.speed($0)), \(Self.enough($0)). There's no provider to check yet." } ?? "Try again in a moment.") }
            return .init(mark: .good, title: "Your provider answers", text: "There was nothing to measure its speed with, but it's there and lets you in.")
        }
        if provider >= Self.fourK {
            return stops > 3 ? .init(mark: .fair, title: "It's fine right now", text: "Your provider sends fast enough for 4K at the moment. What you watched last had to wait \(stops) times, so it isn't always.")
                : .init(mark: .good, title: "Everything is fine", text: "Your provider sends fast enough for 4K.")
        }
        // Who's to blame: the way to the provider can't be faster than the one to the internet.
        if let home, home < Self.fourK, home < provider * 1.6 {
            return provider >= Self.fullHd ? .init(mark: .fair, title: "Fine for Full HD, slow for 4K", text: "That's as much as your internet brings at the moment: \(Self.speed(home)). 4K channels need about 25." + nearer) : slowLine(home)
        }
        let known = home.map { "Your internet brings \(Self.speed($0)), but your provider sends only \(Self.speed(provider))." } ?? "It sends \(Self.speed(provider))."
        if provider >= Self.fullHd { return .init(mark: .fair, title: "Fine for Full HD, slow for 4K", text: known + " 4K channels need about 25, so they may stop now and then.") }
        return .init(mark: .bad, title: "Your provider is slow at the moment", text: known + " Many are busy in the evening. Try a channel in \(provider >= Self.hd ? "HD" : "SD"), or try again later." + (vpn ? " Your VPN may be slowing it down too." : ""))
    }

    private var nearer: String { line == .wifi ? " It's faster near the router." : line == .mobile ? " Wi-Fi may be faster." : "" }
    private func slowLine(_ home: Double) -> Verdict {
        .init(mark: .bad, title: "Your internet is slow at the moment", text: "It brings \(Self.speed(home)). HD needs about 7, and 4K about 25." + (line == .wifi ? " Go nearer to the router, or see whether something else in the house is using it." : line == .mobile ? " Try Wi-Fi, or another place." : "") + (vpn ? " Your VPN may be slowing it down too." : ""))
    }

    struct Row: Equatable, Identifiable { var icon: String, title: String, detail: String, mark: Mark?; var id: String { title } }
    /// What it was put together from.
    var rows: [Row] {
        var out = [Row(icon: line == .none ? "wifi.slash" : line == .mobile ? "antenna.radiowaves.left.and.right" : line == .cable ? "cable.connector" : "wifi", title: "Your internet",
                       detail: place + (home.map { ", \(Self.speed($0))" } ?? "") + (saving ? ", in Low Data Mode" : ""), mark: line == .none ? .bad : home.map(Self.mark))]
        if vpn { out.append(Row(icon: "lock.shield", title: "VPN", detail: "On. Everything takes the way through it.", mark: nil)) }
        guard line != .none else { return out }
        if let answer { out.append(Row(icon: "server.rack", title: "Your provider", detail: String(format: answer < 0.95 ? "Answers in %.1f seconds" : "Takes %.1f seconds to answer", max(0.1, answer)), mark: answer < 1.5 ? .good : answer < 5 ? .fair : .bad)) }
        else if trouble != nil { out.append(Row(icon: "server.rack", title: "Your provider", detail: trouble == .silent ? "Doesn't answer" : trouble == .login ? "Doesn't know this login" : trouble == .off ? "Has turned this login off" : "Has a problem", mark: .bad)) }
        if trouble == nil, ends > 0 || allowed > 0 {
            let left = ends > 0 ? Int((Double(ends - now) / 86_400_000).rounded(.up)) : 999
            out.append(Row(icon: "person.crop.circle", title: "Your subscription", detail: [ends > 0 ? (ended ? "Ended on \(Self.day(ends))" : "Until \(Self.day(ends))") : "", allowed > 0 ? "\(others == 0 ? "none" : "\(others)") of \(allowed) \(allowed == 1 ? "connection" : "connections") in use elsewhere" : ""].filter { !$0.isEmpty }.joined(separator: ", ").first(upper: true),
                           mark: ended || taken ? .bad : left <= 7 ? .fair : .good))
        }
        if let provider { out.append(Row(icon: "speedometer", title: "What it sends", detail: "\(Self.speed(provider)), \(Self.enough(provider))", mark: Self.mark(provider))) }
        if minutes > 0 { out.append(Row(icon: "play.rectangle", title: "What you watched last", detail: stops == 0 ? "Played without a stop for \(minutes) \(minutes == 1 ? "minute" : "minutes")" : "Had to wait \(stops == 1 ? "once" : "\(stops) times") in \(minutes) \(minutes == 1 ? "minute" : "minutes")", mark: stops == 0 ? .good : stops <= 2 ? .fair : .bad)) }
        return out
    }

    private static func day(_ ms: Int) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMMM yyyy"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    /// How fast something comes in: from what had come by when, since its first byte. The first moments don't count, in which it gets going,
    /// and neither does a stop at the end.
    static func pace(_ all: [(at: Double, bytes: Int)]) -> Double? {
        guard let last = all.last, last.at > 0.4 && last.bytes > 100_000 || last.at > 0.02 && last.bytes > 8_000_000 else { return nil }
        let from = min(1.2, last.at * 0.3), a = all.last { $0.at <= from } ?? (at: 0, bytes: 0)
        guard last.at - a.at > 0.01, last.bytes > a.bytes else { return nil }
        return Double(last.bytes - a.bytes) * 8 / (last.at - a.at)
    }
}

private extension String {
    func first(upper: Bool) -> String { upper ? prefix(1).uppercased() + dropFirst() : self }
}
