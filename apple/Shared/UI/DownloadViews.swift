import SwiftUI

/// Small download control beside an episode.
struct EpisodeDownloadIcon: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    @State private var confirmDelete = false
    let item: PlayItem
    var what = "episode"

    var body: some View {
        #if os(iOS)
        let rec = dl.record(item.ref)
        Button {
            if dl.progress[item.ref.key] != nil || rec?.isQueued == true { dl.cancel(item.ref) }
            else if rec?.isDone == true { confirmDelete = true }
            else { model.download(item) }
        } label: {
            Group {
                if let p = dl.progress[item.ref.key] {
                    DownloadRing(progress: p)
                } else if rec?.isDone == true {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.ivory)
                } else if rec?.isQueued == true {
                    Image(systemName: "clock").foregroundColor(Theme.accentBright)
                } else if rec?.waitingForNetwork == true {
                    Image(systemName: "pause.circle").foregroundColor(Theme.accentBright)
                } else if rec?.failure.isEmpty == false {
                    Image(systemName: "exclamationmark.arrow.circlepath").foregroundColor(Theme.amber)
                } else {
                    Image(systemName: "arrow.down.to.line").foregroundColor(Theme.dim)
                }
            }
            .font(.system(size: 19))
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(rec?.isDone == true ? "Delete download" : dl.progress[item.ref.key] != nil ? "Cancel download" : "Download \(what)")
        .confirmationDialog("Delete this download?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete download", role: .destructive) { dl.delete(item.ref) }
        }
        #endif
    }
}

struct DownloadRing: View {
    let progress: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.25), lineWidth: 2.5)
            if progress >= 0 {
                Circle().trim(from: 0, to: max(0.03, progress))
                    .stroke(Theme.accentBright, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            } else {
                ProgressView().scaleEffect(0.6).tint(.white)
            }
        }
        .frame(width: 20, height: 20)
    }
}

#if os(tvOS)
struct DownloadsView: View { var body: some View { EmptyView() } }
#endif
