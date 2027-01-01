import StoreKit
import SwiftUI

/// Apple's own question for stars, when it's the moment for it (see Praise). Apple shows it three times a year at the most, to nobody who has
/// turned it off, and never in a test version.
struct Stars: ViewModifier {
    @EnvironmentObject var model: AppModel
    @AppStorage("praise") private var kept = Data()

    static let page = URL(string: "https://apps.apple.com/app/id6842134228")!
    static let write = URL(string: "https://apps.apple.com/app/id6842134228?action=write-review")!

    func body(content: Content) -> some View {
        content.onChange(of: model.player == nil) { closed in
            guard closed, let w = model.watchedLast else { return }
            model.watchedLast = nil
            #if DEBUG
            if DemoMode.active { return }
            #endif
            var p = Praise(kept)
            let good = p.watched(minutes: w.minutes, stops: w.stops, failed: w.failed, day: Int(Date().timeIntervalSince1970 / 86_400))
            kept = p.data
            guard good, p.mayAsk(version: AppInfo.version, now: nowMs()) else { return }
            Task { @MainActor in
                // Where they are by then is a place to look around, and nothing is open on top of it.
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                guard model.player == nil, model.pinPrompt == nil, model.sending == nil,
                      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
                      scene.keyWindow?.rootViewController?.presentedViewController == nil else { return }
                p.ask(version: AppInfo.version, now: nowMs()); kept = p.data
                AppStore.requestReview(in: scene)
            }
        }
    }
}
