import SwiftUI

#if os(iOS)
/// Small pill showing the playlist in use; tap it to switch to another saved playlist or add one.
struct PlaylistSwitcher: View {
    @EnvironmentObject var model: AppModel
    var label: String? = nil
    var compact = false

    var body: some View {
        Menu {
            Section("Your playlists") {
                ForEach(model.playlists) { p in
                    Button { if p.id != model.activePlaylist?.id { model.selectPlaylist(p) } } label: {
                        if p.id == model.activePlaylist?.id { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                    }
                }
            }
            Button { model.section = .playlists } label: { Label("Add or manage playlists", systemImage: "plus.circle") }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.rectangle.fill").font(.system(size: 12, weight: .bold))
                Text(label ?? model.activePlaylist?.name ?? "Add a playlist").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    .frame(maxWidth: compact ? 90 : nil)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
        }
        .accessibilityLabel("Switch playlist")
    }
}
#endif
