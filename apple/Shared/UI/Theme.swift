import SwiftUI

/// Colours and sizes from the RiggyIPTV design (navy, blue, purple, green), shared with the Fire TV app.
enum Theme {
    #if os(tvOS)
    static let tv = true
    #else
    static let tv = false
    #endif

    static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }

    static let bg = hex(0x070C18)
    static let bgDeep = hex(0x04070F)
    static let rail = hex(0x0A1224)
    static let panel = hex(0x0F1729)
    static let panel2 = hex(0x18233D)
    static let stroke = hex(0x2A3550)
    static let blue = hex(0x2F7BFF)
    static let blueBright = hex(0x59A1FF)
    static let purple = hex(0x8B5CF6)
    static let green = hex(0x22C55E)
    static let red = hex(0xE5484D)
    static let amber = hex(0xF5B83D)
    static let pink = hex(0xFF6B8B)
    static let muted = hex(0xC2CBDD)
    static let dim = hex(0x9AA6BF)

    static let selected = LinearGradient(colors: [hex(0x1E7BFF), hex(0x3B8EFF)], startPoint: .leading, endPoint: .trailing)
    static let background = LinearGradient(colors: [hex(0x0A1430), bg, bgDeep], startPoint: .topLeading, endPoint: .bottomTrailing)

    static func sectionGradient(_ s: AppSection) -> LinearGradient {
        let c: (UInt32, UInt32)
        switch s {
        case .live: c = (0x2F7BFF, 0x0B2C8F)
        case .movies: c = (0xD6334F, 0x5E0F22)
        case .series: c = (0x8B45E8, 0x34106E)
        case .guide: c = (0x14A497, 0x0A4A4B)
        case .favourites: c = (0xFF5C8A, 0x8A1238)
        case .recent: c = (0xF5A524, 0x8A4A06)
        case .downloads: c = (0x14A497, 0x0A4A4B)
        case .playlists: c = (0x3B82F6, 0x6D28D9)
        case .vpn: c = (0x22C55E, 0x0B5E33)
        case .settings: c = (0x64748B, 0x1E293B)
        case .home, .search: c = (0x2F7BFF, 0x8B5CF6)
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
