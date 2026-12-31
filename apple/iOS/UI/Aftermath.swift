import Foundation
import MetricKit

/// After a crash iOS says what it was, when the app is opened again. That's kept for the playback report, which goes nowhere by itself.
final class Aftermath: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = Aftermath()
    private static let key = "aftermath"

    func start() { MXMetricManager.shared.add(self) }

    /// The last few, the newest first.
    static var text: String { (UserDefaults.standard.stringArray(forKey: key) ?? []).joined(separator: "\n") }

    func didReceive(_ payloads: [MXMetricPayload]) {}
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var all: [String] = []
        for p in payloads {
            let day = Fmt.format(Int(p.timeStampEnd.timeIntervalSince1970 * 1000), "yyyy-MM-dd HH:mm")
            for c in p.crashDiagnostics ?? [] {
                let what = [c.exceptionType.map { "exception \($0)" }, c.exceptionCode.map { "code \($0)" }, c.signal.map { "signal \($0)" }, c.terminationReason].compactMap { $0 }.joined(separator: ", ")
                all.append("The app stopped by itself, told \(day), version \(c.applicationVersion) (\(c.metaData.applicationBuildVersion)): \(what)\n   " + CrashTale.frames(c.callStackTree.jsonRepresentation()).joined(separator: " < "))
            }
            for h in p.hangDiagnostics ?? [] where h.hangDuration.converted(to: .seconds).value > 2 {
                all.append("The screen stood still for \(String(format: "%.1f", h.hangDuration.converted(to: .seconds).value)) s, told \(day), version \(h.applicationVersion) (\(h.metaData.applicationBuildVersion))\n   " + CrashTale.frames(h.callStackTree.jsonRepresentation(), most: 10).joined(separator: " < "))
            }
        }
        guard !all.isEmpty else { return }
        UserDefaults.standard.set(Array((all.reversed() + (UserDefaults.standard.stringArray(forKey: Self.key) ?? [])).prefix(4)), forKey: Self.key)
    }
}
