import SwiftUI

#if os(iOS)
/// The playlist in use; tap it to switch to another saved playlist or add one.
struct PlaylistSwitcher: View {
    @EnvironmentObject var model: AppModel
    /// Just the words, under a title.
    var plain = false

    var body: some View {
        Menu {
            Section("Your playlists") {
                ForEach(model.playlists) { p in
                    Button { if p.id != model.activePlaylist?.id { Knock.done(); model.selectPlaylist(p) } } label: {
                        if p.id == model.activePlaylist?.id { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                    }
                }
            }
            Button { model.section = .playlists } label: { Label("Add or manage playlists", systemImage: "plus.circle") }
        } label: {
            HStack(spacing: 5) {
                Text(model.activePlaylist?.name ?? "Add a playlist").font(.system(size: plain ? 13.5 : 14, weight: plain ? .medium : .semibold)).lineLimit(1)
                    .frame(maxWidth: plain ? 220 : 120, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundColor(plain ? Theme.dim : .white)
            .padding(.horizontal, plain ? 0 : 14).frame(height: plain ? 22 : 38)
            .background { if !plain { Capsule().fill(Theme.lacquer) } }
            .overlay { if !plain { Capsule().strokeBorder(Theme.metal, lineWidth: 0.8) } }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Switch playlist")
    }
}
#endif
