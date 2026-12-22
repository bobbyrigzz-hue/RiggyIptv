import SwiftUI

/// "Download" on a movie page: shows progress while saving and offers to delete once saved.
struct DownloadButton: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    @State private var confirmDelete = false
    let item: PlayItem

    var body: some View {
        #if os(iOS)
        let rec = dl.record(item.ref)
        if let p = dl.progress[item.ref.key] {
            Button { dl.cancel(item.ref) } label: {
                HStack(spacing: 8) {
                    DownloadRing(progress: p)
                    Text(p < 0 ? "Downloading…" : "Downloading \(Int(p * 100))%")
                }
            }
            .buttonStyle(PillButtonStyle())
            .accessibilityHint("Tap to cancel")
        } else if rec?.isDone == true {
            Button { confirmDelete = true } label: {
                Label("Downloaded", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(PillButtonStyle())
            .confirmationDialog("Delete this download?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete download", role: .destructive) { dl.delete(item.ref) }
            } message: {
                Text("You can still stream it while you're online.")
            }
        } else if rec?.isQueued == true {
            Button { dl.cancel(item.ref) } label: { Label(dl.isHeld ? "Waits while you watch" : "In the queue", systemImage: "clock") }
                .buttonStyle(PillButtonStyle())
                .accessibilityHint("Tap to cancel")
        } else {
            Button { model.download(item) } label: {
                Label(rec?.waitingForNetwork == true ? "Paused · tap to resume" : rec?.failure.isEmpty == false ? "Retry download" : "Download",
                      systemImage: rec?.waitingForNetwork == true ? "pause.circle" : "arrow.down.circle")
            }
            .buttonStyle(PillButtonStyle())
        }
        #endif
    }
}

/// Small download control beside an episode.
struct EpisodeDownloadIcon: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared
    @State private var confirmDelete = false
    let item: PlayItem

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
                    Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.green)
                } else if rec?.isQueued == true {
                    Image(systemName: "clock").foregroundColor(Theme.accentBright)
                } else if rec?.waitingForNetwork == true {
                    Image(systemName: "pause.circle").foregroundColor(Theme.accentBright)
                } else if rec?.failure.isEmpty == false {
                    Image(systemName: "exclamationmark.arrow.circlepath").foregroundColor(Theme.amber)
                } else {
                    Image(systemName: "arrow.down.circle").foregroundColor(Theme.muted)
                }
            }
            .font(.system(size: 22))
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(rec?.isDone == true ? "Delete download" : dl.progress[item.ref.key] != nil ? "Cancel download" : "Download episode")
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

/// Everything saved on this device. Plays without internet.
struct DownloadsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var dl = DownloadManager.shared

    var body: some View {
        if dl.records.isEmpty {
            MessageView(icon: "arrow.down.circle", title: "No downloads yet",
                        text: "Open a movie or a series and tap Download to watch it without Wi-Fi or mobile data.")
        } else {
            List {
                Section {
                    ForEach(dl.records) { r in
                        row(r).listRowBackground(Theme.panel)
                    }
                    .onDelete { offsets in
                        let refs = offsets.map { dl.records[$0].ref }
                        for ref in refs { dl.delete(ref) }
                    }
                } footer: {
                    Text("\(ByteCountFormatter.string(fromByteCount: dl.totalBytes, countStyle: .file)) used on this iPhone. Swipe left on a download to delete it.")
                        .font(Theme.small).foregroundColor(Theme.dim)
                }
            }
            #if os(iOS)
            .scrollContentBackground(.hidden)
            #endif
        }
    }

    private func row(_ r: DownloadRecord) -> some View {
        let p = dl.progress[r.id]
        return Button {
            if r.isDone { model.playDownload(r) }
            else if p == nil && !r.isQueued { model.download(r.playItem) }
        } label: {
            HStack(spacing: 12) {
                RemoteImage(url: r.image, placeholder: "film")
                    .frame(width: 84, height: 48)
                    .background(Theme.panel2)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.title).font(Theme.bodyBold).foregroundColor(.white).lineLimit(1)
                    if !r.subtitle.isEmpty {
                        Text(r.subtitle).font(Theme.small).foregroundColor(Theme.dim).lineLimit(1)
                    }
                    if let p {
                        if p >= 0 {
                            ProgressView(value: p).tint(Theme.accentBright)
                        } else {
                            Text("Downloading…").font(Theme.small).foregroundColor(Theme.muted)
                        }
                    } else if r.isQueued {
                        Label(dl.isHeld ? "Waits while you watch" : "In the queue", systemImage: "clock").font(Theme.small).foregroundColor(Theme.muted)
                    } else if r.isDone {
                        Text(ByteCountFormatter.string(fromByteCount: r.bytes, countStyle: .file)).font(Theme.small).foregroundColor(Theme.muted)
                    } else if !r.failure.isEmpty {
                        Text(r.failure).font(Theme.small).foregroundColor(r.waitingForNetwork == true ? Theme.accentBright : Theme.amber).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if p != nil || r.isQueued {
                    Button { dl.cancel(r.ref) } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(Theme.dim)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel download")
                } else if r.isDone {
                    Image(systemName: "play.circle.fill").font(.system(size: 26)).foregroundColor(Theme.accentBright)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
