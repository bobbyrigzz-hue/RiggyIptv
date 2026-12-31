import SwiftUI

extension AppModel {
    /// What there is to know when something doesn't play well: the phone, the settings that matter, and what happened to the last
    /// channels and films. There's no address and no login in it.
    func report() -> String {
        var u = utsname(); uname(&u)
        let phone = withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let dl = DownloadManager.shared, n = connections
        var out = ["RiggyIPTV \(AppInfo.version) (\(AppInfo.build)), \(phone), iOS \(UIDevice.current.systemVersion), \(dl.line)"]
        var set = ["player \(settings.playerEngine)", "format \(settings.liveFormat.label)", n == 0 ? "connections not known" : "\(n) connection\(n == 1 ? "" : "s")"]
        if settings.evenSound { set.append("even volume") }
        if settings.lips != 0 || !settings.lipsOf.isEmpty { set.append("lip sync moved") }
        if dl.isBusy { set.append("a download is running") }
        if vpn == .active { set.append("VPN") }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { set.append("low power mode") }
        switch ProcessInfo.processInfo.thermalState { case .serious: set.append("the phone is hot"); case .critical: set.append("the phone is far too hot"); default: break }
        out.append(set.joined(separator: ", "))
        let story = RiggyEngine.story { Fmt.format(Int($0.timeIntervalSince1970 * 1000), "HH:mm:ss") }
        out.append(story.isEmpty ? "Nothing has been played since the app was opened." : "\n" + story)
        if !Aftermath.text.isEmpty { out.append("\n" + Aftermath.text) }
        return out.joined(separator: "\n")
    }

    func copyReport() {
        UIPasteboard.general.string = report()
        Knock.done()
    }
}

/// Copies the report, and says that it did.
struct CopyReport<L: View>: View {
    @EnvironmentObject var model: AppModel
    @ViewBuilder let label: (_ copied: Bool) -> L
    @State private var copied = false
    var body: some View {
        Button {
            model.copyReport()
            withAnimation(.easeOut(duration: 0.2)) { copied = true }
            Task { try? await Task.sleep(nanoseconds: 2_500_000_000); withAnimation(.easeOut(duration: 0.2)) { copied = false } }
        } label: { label(copied) }
        .accessibilityLabel(copied ? "Copied" : "Copy the playback report")
    }
}
