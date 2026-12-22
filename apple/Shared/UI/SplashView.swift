import SwiftUI

/// A one-second opening: speed stripes sweep across, the mark lands, and the app appears. Tap to skip.
struct SplashView: View {
    let onFinish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false
    @State private var stripes = false
    @State private var leaving = false
    @State private var finished = false

    var body: some View {
        ZStack {
            Theme.bgDeep.ignoresSafeArea()
            GeometryReader { g in
                HStack(spacing: g.size.width * 0.05) {
                    ForEach([0.34, 0.13, 0.05], id: \.self) { w in
                        Rectangle().fill(LinearGradient(colors: [Theme.accentBright, Theme.hex(0x6E0616)], startPoint: .top, endPoint: .bottom))
                            .frame(width: g.size.width * w)
                    }
                }
                .frame(height: g.size.height * 1.4)
                .rotationEffect(.degrees(24))
                .position(x: stripes ? g.size.width * 0.62 : -g.size.width, y: g.size.height / 2)
                .opacity(0.55)
            }
            .ignoresSafeArea()
            VStack(spacing: 18) {
                Image("logo").resizable().scaledToFit().frame(width: 124, height: 124)
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                Wordmark(size: 40)
            }
            .scaleEffect(landed ? 1 : 0.8)
            .opacity(landed ? 1 : 0)
        }
        .opacity(leaving ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .onAppear {
            if reduceMotion { landed = true; stripes = true } else {
                withAnimation(.easeOut(duration: 0.5)) { stripes = true }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.15)) { landed = true }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: finish)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RiggyIPTV")
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        withAnimation(.easeIn(duration: 0.25)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onFinish() }
    }
}
