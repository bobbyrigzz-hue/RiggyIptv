import SwiftUI

/// The work of others that's in the app: what it does here, whose it is, and the licence they give it under.
struct BorrowedPart: Identifiable, Hashable {
    let name: String, does: String, who: String, under: [String], from: String
    var id: String { name }
    /// "LGPL 3", as people know it.
    var licence: String { under.first.map { ["LGPL-2.1": "LGPL 2.1", "LGPL-3": "LGPL 3", "Apache-2.0": "Apache 2.0", "BSD-2": "BSD", "BSD-3": "BSD", "FTL": "FreeType licence", "HarfBuzz": "MIT", "zlib": "zlib"][$0] ?? $0 } ?? "" }

    /// (MPVKit's own build, without the parts under the GPL.)
    static let all: [BorrowedPart] = [
        .init(name: "FFmpeg", does: "Reads and decodes channels and films", who: "Copyright © the FFmpeg developers", under: ["LGPL-3", "GPL-3", "LGPL-2.1"], from: "https://ffmpeg.org"),
        .init(name: "mpv", does: "A second player, for what the first can't play", who: "Copyright © the mpv developers", under: ["LGPL-3", "GPL-3", "LGPL-2.1"], from: "https://mpv.io"),
        .init(name: "MPVKit", does: "FFmpeg and mpv, built for iPhone", who: "Copyright © the MPVKit authors", under: ["LGPL-3", "GPL-3"], from: "https://github.com/mpvkit/MPVKit"),
        .init(name: "VLCKit and libVLC", does: "A third player, and films in unusual formats", who: "Copyright © VideoLAN and the VLC authors", under: ["LGPL-2.1"], from: "https://code.videolan.org/videolan/VLCKit"),
        .init(name: "libplacebo", does: "Colours and HDR", who: "Copyright © Niklas Haas and the libplacebo authors", under: ["LGPL-2.1"], from: "https://code.videolan.org/videolan/libplacebo"),
        .init(name: "dav1d", does: "Decodes AV1", who: "Copyright © 2018–2025, VideoLAN and dav1d authors. All rights reserved.", under: ["BSD-2", "AOM"], from: "https://code.videolan.org/videolan/dav1d"),
        .init(name: "uavs3d", does: "Decodes AVS3", who: "Copyright © 2018–2019, Digital Media R&D Center, Peking University Shenzhen Graduate School, and the uavs3d authors", under: ["BSD-3"], from: "https://github.com/uavs3/uavs3d"),
        .init(name: "libdovi", does: "Reads Dolby Vision's notes", who: "Copyright © quietvoid", under: ["MIT"], from: "https://github.com/quietvoid/dovi_tool"),
        .init(name: "libbluray", does: "Reads Blu-ray discs", who: "Copyright © VideoLAN and the libbluray authors", under: ["LGPL-2.1"], from: "https://code.videolan.org/videolan/libbluray"),
        .init(name: "libass", does: "Draws subtitles", who: "Copyright © 2006–2025, Evgeniy Stepanov, Grigori Goronzy and the libass contributors", under: ["ISC"], from: "https://github.com/libass/libass"),
        .init(name: "FreeType", does: "The letters of subtitles", who: "Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved.", under: ["FTL"], from: "https://freetype.org"),
        .init(name: "HarfBuzz", does: "Puts letters together", who: "Copyright © Google, Inc., Red Hat, Inc., Behdad Esfahbod and the HarfBuzz authors", under: ["HarfBuzz"], from: "https://harfbuzz.github.io"),
        .init(name: "FriBidi", does: "Writing from right to left", who: "Copyright © Behdad Esfahbod, Dov Grobgeld and the FriBidi authors", under: ["LGPL-2.1"], from: "https://github.com/fribidi/fribidi"),
        .init(name: "libunibreak", does: "Where a line may end", who: "Copyright © 2008–2022, Wu Yongwei, Tom Hacohen, Petr Filipsky and Andreas Röver", under: ["zlib"], from: "https://github.com/adah1972/libunibreak"),
        .init(name: "uchardet", does: "Finds out how a subtitle file is written", who: "Copyright © the Mozilla and uchardet authors", under: ["LGPL-2.1"], from: "https://www.freedesktop.org/wiki/Software/uchardet/"),
        .init(name: "Little CMS", does: "Colour profiles", who: "Copyright © 1998–2023, Marti Maria Saguer", under: ["MIT"], from: "https://www.littlecms.com"),
        .init(name: "GnuTLS", does: "Safe connections", who: "Copyright © the GnuTLS authors and the Free Software Foundation", under: ["LGPL-2.1"], from: "https://www.gnutls.org"),
        .init(name: "Nettle", does: "Ciphers for GnuTLS", who: "Copyright © Niels Möller and the Nettle authors", under: ["LGPL-3", "GPL-3"], from: "https://www.lysator.liu.se/~nisse/nettle/"),
        .init(name: "GMP", does: "Large numbers for GnuTLS", who: "Copyright © the Free Software Foundation", under: ["LGPL-3", "GPL-3"], from: "https://gmplib.org"),
        .init(name: "OpenSSL", does: "Safe connections", who: "Copyright © the OpenSSL Project Authors", under: ["Apache-2.0"], from: "https://www.openssl.org"),
        .init(name: "MoltenVK", does: "Lets mpv draw with Metal", who: "Copyright © The Brenwill Workshop Ltd. and the MoltenVK authors", under: ["Apache-2.0"], from: "https://github.com/KhronosGroup/MoltenVK"),
        .init(name: "Shaderc", does: "Makes small programs for the graphics chip", who: "Copyright © the Shaderc authors", under: ["Apache-2.0"], from: "https://github.com/google/shaderc"),
        .init(name: "circle-flags", does: "The round flags", who: "Copyright © HatScripts", under: ["MIT"], from: "https://github.com/HatScripts/circle-flags"),
    ]
    static let ours = "https://github.com/bobbyrigzz-hue/RiggyIptv"

    /// The texts, by what they're called in `under`; each cut into paragraphs, which flow as wide as the page is.
    static func text(_ id: String) -> [String] {
        guard let u = Bundle.main.url(forResource: "Licences", withExtension: "txt"), let all = try? String(contentsOf: u, encoding: .utf8),
              let from = all.range(of: "=== \(id)\n") else { return [] }
        let rest = all[from.upperBound...], end = rest.range(of: "\n=== ")?.lowerBound ?? rest.endIndex
        return rest[..<end].components(separatedBy: "\n\n").map { $0.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ") }.filter { !$0.isEmpty }
    }
}

struct LicencesScreen: View {
    var body: some View {
        SoftScroll {
            VStack(alignment: .leading, spacing: 18) {
                Text("RiggyIPTV stands on the work of many others, who give it away for everybody to use.").font(.system(size: 15)).foregroundColor(Theme.muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                VStack(spacing: 0) {
                    ForEach(BorrowedPart.all) { p in
                        NavigationLink { LicencePage(part: p).screenBackground() } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2.5) {
                                    Text(p.name).font(.system(size: 16, weight: .medium)).foregroundColor(.white)
                                    Text(p.does).font(.system(size: 13)).foregroundColor(Theme.dim)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text(p.licence).font(.system(size: 13)).foregroundColor(Theme.dim).lineLimit(1)
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.dim)
                            }
                            .padding(.horizontal, 15).padding(.vertical, 10).frame(minHeight: 54).contentShape(Rectangle())
                        }
                        .buttonStyle(RowPress())
                        if p != BorrowedPart.all.last { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 15) }
                    }
                }
                .lacquer(20)
                VStack(alignment: .leading, spacing: 8) {
                    Text("RiggyIPTV's own code is public too. With it the app can be built again with other versions of these parts.").fixedSize(horizontal: false, vertical: true)
                    if let u = URL(string: BorrowedPart.ours) { Link(destination: u) { Text("The code on GitHub").fontWeight(.semibold).foregroundColor(.white) } }
                }
                .font(.system(size: 13.5)).foregroundColor(Theme.dim).lineSpacing(2.5).padding(.horizontal, 6)
            }
            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 44)
            .frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .navigationTitle("Open-source software").navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicencePage: View {
    let part: BorrowedPart
    @State private var texts: [String] = []
    var body: some View {
        SoftScroll {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(part.name).font(.wide(21, .bold)).foregroundColor(.white)
                Text(part.who).font(.system(size: 14.5)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
                if let u = URL(string: part.from) { Link(destination: u) { Text(part.from.replacingOccurrences(of: "https://", with: "")).font(.system(size: 14.5, weight: .semibold)).foregroundColor(.white).multilineTextAlignment(.leading) } }
                Rectangle().fill(.white.opacity(0.09)).frame(height: 0.6).padding(.vertical, 6)
                ForEach(Array(texts.enumerated()), id: \.offset) { _, t in
                    Text(t).font(.system(size: 12.5)).foregroundColor(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 44)
            .frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let p = part
            texts = await Task.detached(priority: .userInitiated) { p.under.flatMap(BorrowedPart.text) }.value
        }
    }
}
