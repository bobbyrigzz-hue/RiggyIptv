import SwiftUI

/// Colours and sizes of the RiggyIPTV design: red on near-black.
enum Theme {
    #if os(tvOS)
    static let tv = true
    #else
    static let tv = false
    #endif

    static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }

    static let bg = hex(0x0D0708)
    static let bgDeep = hex(0x070304)
    static let rail = hex(0x140A0C)
    static let panel = hex(0x1B1012)
    static let panel2 = hex(0x2B1A1D)
    static let stroke = hex(0x3D262A)
    /// The brand red, for fills behind white text, and a lighter one for icons, links and progress on dark.
    static let accent = hex(0xDB1430)
    static let accentBright = hex(0xFF5A5F)
    static let ember = hex(0xC2410C)
    static let green = hex(0x22C55E)
    /// Destructive actions: outlined rather than filled, so they don't look like the main button.
    static let red = hex(0xFF6B6B)
    static let amber = hex(0xF5B83D)
    static let pink = hex(0xFF6B8B)
    static let muted = hex(0xE0D2D3)
    static let dim = hex(0xB09A9C)

    static let selected = LinearGradient(colors: [hex(0xDB1430), hex(0xE92B3A)], startPoint: .leading, endPoint: .trailing)
    static let background = LinearGradient(colors: [hex(0x24090E), bg, bgDeep], startPoint: .top, endPoint: .bottom)

    /// Every section has its own shade of the brand's reds, from ember to garnet.
    static func sectionGradient(_ s: AppSection) -> LinearGradient {
        let c: (UInt32, UInt32)
        switch s {
        case .live: c = (0xFF4B45, 0xC50F2B)
        case .guide: c = (0xF9752F, 0xB93A0A)
        case .catchup: c = (0xF59A23, 0xB45309)
        case .movies: c = (0xE0244F, 0x8B0B36)
        case .series: c = (0xC43A78, 0x6E1550)
        case .downloads: c = (0xA8485A, 0x5C1F2D)
        case .favourites: c = (0xFF5C7E, 0xA3173F)
        case .recent: c = (0xF59A23, 0xB45309)
        case .playlists: c = (0xF9752F, 0xB93A0A)
        case .vpn: c = (0x2FA866, 0x135C36)
        case .settings: c = (0x8A7377, 0x4A393C)
        case .home, .search: c = (0xFF4B45, 0xC50F2B)
        }
        return LinearGradient(colors: [hex(c.0), hex(c.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // Type scale: TVs are read from across the room.
    static let hero = Font.system(size: tv ? 52 : 30, weight: .bold)
    static let title = Font.system(size: tv ? 38 : 22, weight: .bold)
    static let heading = Font.system(size: tv ? 30 : 18, weight: .semibold)
    static let body = Font.system(size: tv ? 26 : 16)
    static let bodyBold = Font.system(size: tv ? 26 : 16, weight: .semibold)
    static let small = Font.system(size: tv ? 22 : 13)
    static let tiny = Font.system(size: tv ? 19 : 11, weight: .semibold)

    static let pad: CGFloat = tv ? 48 : 16
    static let gap: CGFloat = tv ? 28 : 12
    static let corner: CGFloat = tv ? 20 : 14
    static let rowHeight: CGFloat = tv ? 96 : 64
    static let posterWidth: CGFloat = tv ? 230 : 110
    static let logoSize: CGFloat = tv ? 64 : 40
}
