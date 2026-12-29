import SwiftUI

/// A line of subtitles: white, with a black line around it or on a dark box.
struct Words: View {
    let text: String
    let size: CGFloat
    let boxed: Bool

    var body: some View {
        if boxed {
            letters.foregroundColor(.white)
                .padding(.horizontal, size * 0.5).padding(.vertical, size * 0.2)
                .background(RoundedRectangle(cornerRadius: size * 0.35, style: .continuous).fill(Color.black.opacity(0.66)))
        } else {
            let line = max(0.7, size * 0.055)
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let turn = Double(i) * .pi / 4
                    letters.foregroundColor(.black).offset(x: cos(turn) * line, y: sin(turn) * line)
                }
                .accessibilityHidden(true)
                letters.foregroundColor(.white)
            }
            .compositingGroup().shadow(color: .black.opacity(0.55), radius: size * 0.12, y: size * 0.05)
        }
    }

    private var letters: some View {
        Text(text).font(.system(size: size, weight: .semibold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    /// A share of the picture's height, as on a television, but large enough to read on a phone that's held upright.
    static func size(in space: CGSize, mini: Bool) -> CGFloat {
        if mini { return 10 }
        return max(17, min(space.height, space.width * 9 / 16) * 0.052)
    }
}
