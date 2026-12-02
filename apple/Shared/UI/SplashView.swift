import SwiftUI

/// The RiggyIPTV TV mark (antenna, screen, play button) as a line, so it can draw itself.
struct TvMarkShape: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height) / 100
        let ox = r.midX - 50 * s, oy = r.midY - 50 * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var path = Path()
        path.move(to: p(35, 6)); path.addLine(to: p(50, 21)); path.addLine(to: p(65, 6))
        path.addRoundedRect(in: CGRect(x: ox + 5 * s, y: oy + 23 * s, width: 90 * s, height: 72 * s),
                            cornerSize: CGSize(width: 14 * s, height: 14 * s))
        return path
    }
}

struct PlayTriangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Neon perspective grid that scrolls towards the viewer.
struct NeonGrid: View {
    var body: some View {
        TimelineView(.animation) { t in
            Canvas { ctx, size in
                let phase = CGFloat(t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2)
                let horizon = size.height * 0.58
                let blue = Color(red: 0.23, green: 0.56, blue: 1)
                // Lines running to the vanishing point.
                for i in -12...12 {
                    var line = Path()
                    line.move(to: CGPoint(x: size.width / 2 + CGFloat(i) * 14, y: horizon))
                    line.addLine(to: CGPoint(x: size.width / 2 + CGFloat(i) * size.width / 5, y: size.height))
                    ctx.stroke(line, with: .color(blue.opacity(0.28)), lineWidth: 1)
                }
                // Horizontal lines spaced further apart as they come closer, moving down.
                for k in 0..<14 {
                    let d = (CGFloat(k) + phase) / 14
                    let y = horizon + (size.height - horizon) * d * d
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(line, with: .color(blue.opacity(0.08 + 0.35 * d)), lineWidth: 1)
                }
            }
        }
        .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
    }
}

/// A short "Welcome to RiggyIPTV" intro: the TV mark draws itself in neon, the name flickers on,
/// a light sweeps across, then everything fades into the app. Tap to skip.
struct SplashView: View {
    let onFinish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var draw: CGFloat = 0
    @State private var playIn = false
    @State private var glow = false
    @State private var letters = 0
    @State private var welcomeIn = false
    @State private var sweep: CGFloat = -1
    @State private var leaving = false
    @State private var finished = false

    private let name = Array("RiggyIPTV")

    var body: some View {
        ZStack {
            Theme.bgDeep.ignoresSafeArea()
            RadialGradient(colors: [Theme.blue.opacity(glow ? 0.45 : 0.15), Theme.purple.opacity(0.12), .clear],
                           center: .center, startRadius: 10, endRadius: glow ? 420 : 260)
                .ignoresSafeArea()
            if !reduceMotion { NeonGrid().ignoresSafeArea().opacity(0.9) }

            VStack(spacing: 22) {
                ZStack {
                    TvMarkShape()
                        .trim(from: 0, to: draw)
                        .stroke(LinearGradient(colors: [Theme.blueBright, Theme.purple], startPoint: .topLeading, endPoint: .bottomTrailing),
                                style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                        .shadow(color: Theme.blueBright.opacity(0.9), radius: glow ? 14 : 4)
                    PlayTriangle()
                        .fill(LinearGradient(colors: [.white, Theme.blueBright], startPoint: .top, endPoint: .bottom))
                        .frame(width: 26, height: 30)
                        .offset(x: 3, y: 9)
                        .scaleEffect(playIn ? 1 : 0.2)
                        .opacity(playIn ? 1 : 0)
                        .shadow(color: .white.opacity(0.8), radius: playIn ? 10 : 0)
                }
                .frame(width: 110, height: 110)

                VStack(spacing: 6) {
                    Text("WELCOME TO")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .tracking(welcomeIn ? 6 : 14)
                        .foregroundColor(Theme.muted)
                        .opacity(welcomeIn ? 1 : 0)
                    HStack(spacing: 0) {
                        ForEach(name.indices, id: \.self) { i in
                            Text(String(name[i]))
                                .font(.system(size: 44, weight: .heavy))
                                .italic(i >= 5)
                                .foregroundColor(i >= 5 ? Theme.blueBright : .white)
                                .opacity(i < letters ? 1 : 0)
                                .blur(radius: i < letters ? 0 : 8)
                                .offset(y: i < letters ? 0 : 10)
                                .shadow(color: (i >= 5 ? Theme.blueBright : Color.white).opacity(0.7), radius: glow ? 10 : 2)
                        }
                    }
                    .overlay(sweepLight.mask(nameText))
                }
            }
            .scaleEffect(leaving ? 1.15 : 1)
            .opacity(leaving ? 0 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .onAppear(perform: run)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Welcome to RiggyIPTV")
    }

    private var nameText: some View {
        HStack(spacing: 0) {
            ForEach(name.indices, id: \.self) { i in
                Text(String(name[i])).font(.system(size: 44, weight: .heavy)).italic(i >= 5)
            }
        }
    }

    private var sweepLight: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, .white.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.35)
                .offset(x: g.size.width * sweep)
        }
    }

    private func run() {
        if reduceMotion {
            draw = 1; playIn = true; letters = name.count; welcomeIn = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { finish() }
            return
        }
        withAnimation(.easeInOut(duration: 0.9)) { draw = 1 }
        withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { glow = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { playIn = true }
        }
        for i in 0..<name.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85 + Double(i) * 0.06) {
                withAnimation(.easeOut(duration: 0.25)) { letters = i + 1 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.easeOut(duration: 0.6)) { welcomeIn = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.55) {
            withAnimation(.easeInOut(duration: 0.7)) { sweep = 1.2 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { finish() }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        withAnimation(.easeIn(duration: 0.35)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onFinish() }
    }
}
