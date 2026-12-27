import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
#if os(iOS)
import UniformTypeIdentifiers
#endif

#if os(tvOS)
struct PlaylistsView: View {
    @EnvironmentObject var model: AppModel
    @State private var toDelete: Playlist?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                HStack {
                    #if os(tvOS)
                    ScreenTitle(title: "Playlists", subtitle: "Your logins are stored encrypted on this device only.")
                    #else
                    Text("Your logins are stored encrypted on this device only.").font(Theme.small).foregroundColor(Theme.dim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    #endif
                    NavigationLink("Add playlist") { AddPlaylistView(editing: nil) }.buttonStyle(PillButtonStyle(primary: true))
                }
                if model.playlists.isEmpty {
                    Panel {
                        Text("No playlists yet").font(Theme.heading).foregroundColor(.white)
                        Text("Add the Xtream Codes login or M3U link from your TV provider, or scan the QR code below with a phone to send it here.")
                            .font(Theme.body).foregroundColor(Theme.muted)
                    }
                }
                ForEach(model.playlists) { p in row(p) }
                PhonePairingPanel()
                Text("RiggyIPTV doesn't provide any channels or content. Use playlists from a provider you have the rights to watch.")
                    .font(Theme.small).foregroundColor(Theme.dim)
            }
            .padding(Theme.pad)
        }
        .confirmationDialog("Delete this playlist?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete \(toDelete?.name ?? "")", role: .destructive) { if let p = toDelete { model.deletePlaylist(p) }; toDelete = nil }
            Button("Cancel", role: .cancel) { toDelete = nil }
        } message: {
            Text("Its favourites and watch history are removed too.")
        }
    }

    private func row(_ p: Playlist) -> some View {
        let active = p.id == model.settings.activePlaylistId
        let expired = p.expiresAt > 0 && p.expiresAt < nowMs()
        return Panel {
            HStack(spacing: 10) {
                Text(p.name).font(Theme.heading).foregroundColor(.white).lineLimit(1)
                if active { Badge(text: "IN USE", color: Theme.green) }
                Badge(text: p.type.label, color: Theme.panel2)
            }
            if p.expiresAt > 0 {
                Text(expired ? "This account has expired. Contact your provider to renew it." : "Expires \(XtreamParser.formatDate(p.expiresAt))")
                    .font(Theme.small).foregroundColor(expired ? Theme.hex(0xFF9EA2) : Theme.dim)
            }
            if p.isInsecureHttp {
                Text("This provider uses an unencrypted (http) connection.").font(Theme.small).foregroundColor(Theme.dim)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    if !active { Button("Use this playlist") { model.selectPlaylist(p) }.buttonStyle(PillButtonStyle(primary: true)) }
                    Button("Refresh") { model.refreshPlaylist(p) }.buttonStyle(PillButtonStyle())
                    NavigationLink("Edit") { AddPlaylistView(editing: p) }.buttonStyle(PillButtonStyle())
                    Button("Delete") { toDelete = p }.buttonStyle(PillButtonStyle(destructive: true))
                }
                .padding(.vertical, Theme.tv ? 14 : 2).padding(.horizontal, 4)
            }
        }
    }
}

private enum FormKind: String, CaseIterable, Identifiable {
    case xtream = "Xtream Codes", m3u = "M3U link", file = "M3U file"
    var id: String { rawValue }
}

struct AddPlaylistView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let editing: Playlist?

    @State private var kind: FormKind = .xtream
    @State private var name = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var url = ""
    @State private var epgUrl = ""
    @State private var error: String?
    @State private var pickingFile = false
    @State private var loaded = false

    init(editing: Playlist?) { self.editing = editing }

    private var kinds: [FormKind] {
        if let e = editing { return [e.type == .xtream ? .xtream : e.type == .m3uUrl ? .m3u : .file] }
        #if os(iOS)
        return FormKind.allCases
        #else
        return [.xtream, .m3u]
        #endif
    }

    var body: some View {
        ScrollView {
            #if os(tvOS)
            HStack(alignment: .top, spacing: Theme.pad) {
                form.frame(maxWidth: .infinity)
                if editing == nil { PhonePairingPanel(compact: true).frame(width: 440) }
            }
            .padding(Theme.pad)
            #else
            VStack(spacing: Theme.gap) {
                form
                if editing == nil { PhonePairingPanel(compact: true) }
            }
            .padding(Theme.pad)
            #endif
        }
        .navigationTitle(editing == nil ? "Add playlist" : "Edit playlist")
        .onAppear(perform: fill)
        #if os(iOS)
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [UTType(filenameExtension: "m3u") ?? .data, UTType(filenameExtension: "m3u8") ?? .data, .plainText, .data]) { result in
            switch result {
            case .success(let u): error = model.importM3uFile(u, name: name, epgUrl: epgUrl); if error == nil { dismiss() }
            case .failure: error = "The file couldn't be opened."
            }
        }
        #endif
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenTitle(title: editing == nil ? "Add a playlist" : "Edit \(editing?.name ?? "")",
                        subtitle: "Fill in the boxes in any order, then save.")
            if kinds.count > 1 {
                HStack(spacing: 10) {
                    ForEach(kinds) { k in
                        Button(k.rawValue) { kind = k; error = nil }.buttonStyle(PillButtonStyle(primary: kind == k))
                    }
                }
            }
            field("Name (optional)", $name)
            switch kind {
            case .xtream:
                if editing == nil || editing?.type == .xtream {
                    field("Server address, e.g. http://example.com:8080", $server, url: true)
                    field("Username", $username)
                    field("Password", $password, secure: true)
                }
            case .m3u:
                if editing == nil { field("Playlist link (http:// or https://)", $url, url: true) }
            case .file:
                if editing == nil {
                    Text("Choose an .m3u file from Files. It's copied into the app, so it keeps working if the original moves.")
                        .font(Theme.small).foregroundColor(Theme.muted)
                }
            }
            field("TV guide (XMLTV) link, optional", $epgUrl, url: true)

            if let error {
                Text(error).font(Theme.body).foregroundColor(Theme.hex(0xFF9EA2)).fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: Theme.gap) {
                Button(action: save) {
                    if model.busy { ProgressView().tint(.white) } else { Text(saveTitle) }
                }
                .buttonStyle(PillButtonStyle(primary: true))
                .disabled(model.busy)
                if model.busy { Text("Checking with your provider…").font(Theme.small).foregroundColor(Theme.muted) }
            }
        }
    }

    private var saveTitle: String {
        if editing != nil { return "Save" }
        return kind == .file ? "Choose file" : "Save and load"
    }

    private func field(_ label: String, _ text: Binding<String>, secure: Bool = false, url: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Theme.small).foregroundColor(Theme.dim)
            Group {
                if secure { SecureField(label, text: text) } else { TextField(label, text: text) }
            }
            .font(Theme.body)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(url ? .URL : .default)
            #endif
            .padding(Theme.tv ? 16 : 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel2))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.metal, lineWidth: 1))
        }
    }

    private func fill() {
        guard !loaded else { return }
        loaded = true
        kind = kinds.first ?? .xtream
        guard let p = editing else { return }
        name = p.name
        epgUrl = p.epgUrl
        switch p.type {
        case .xtream: server = p.source; username = p.username; password = p.password
        case .m3uUrl: url = p.source
        case .m3uFile: break
        }
    }

    private func save() {
        error = nil
        if let p = editing, p.type != .xtream {
            model.saveDetailsOnly(p, name: name, epgUrl: epgUrl)
            dismiss()
            return
        }
        switch kind {
        case .file:
            pickingFile = true
        case .xtream:
            Task {
                error = await model.saveXtream(editing: editing, name: name, server: server, username: username, password: password, epgUrl: epgUrl)
                if error == nil { dismiss() }
            }
        case .m3u:
            Task {
                error = await model.saveM3uUrl(editing: editing, name: name, url: url, epgUrl: epgUrl)
                if error == nil { dismiss() }
            }
        }
    }
}

// MARK: add from phone

struct PhonePairingPanel: View {
    @EnvironmentObject var model: AppModel
    var compact = false

    var body: some View {
        let link = model.pairingLink
        ReadablePanel {
            Text("Add from your phone").font(Theme.heading).foregroundColor(.white)
            Text("Scan the code with a phone camera, or share the link, to type the playlist on a phone. It's encrypted for this device and appears here automatically.")
                .font(Theme.small).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: Theme.gap) {
                QrCodeView(text: link)
                    .frame(width: Theme.tv ? 300 : 170, height: Theme.tv ? 300 : 170)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Device code").font(Theme.tiny).foregroundColor(Theme.dim)
                    Text(model.pairing.deviceCode).font(.system(size: Theme.tv ? 30 : 18, weight: .bold, design: .monospaced)).foregroundColor(.white)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    #if os(iOS)
                    ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") }
                        .buttonStyle(PillButtonStyle())
                    #endif
                    Button("Check now") { model.checkPhonePlaylists(force: true) }.buttonStyle(PillButtonStyle())
                }
            }
            if !model.phoneStatus.isEmpty {
                Text(model.phoneStatus).font(Theme.tiny).foregroundColor(Theme.dim)
            }
        }
        .task {
            // Look for playlists sent from a phone every 10 seconds while this panel is on screen.
            while !Task.isCancelled {
                model.checkPhonePlaylists(force: true)
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
    }
}
#endif

struct QrCodeView: View {
    let text: String
    @State private var picture: CGImage?

    var body: some View {
        ZStack {
            Color.white
            if let picture {
                Image(decorative: picture, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(Theme.tv ? 16 : 10)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        // Made away from the screen: starting up the picture maker takes a moment.
        .task(id: text) {
            let t = text
            picture = await Task.detached(priority: .userInitiated) { Self.render(t) }.value
        }
    }

    static func render(_ text: String) -> CGImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage else { return nil }
        return CIContext().createCGImage(out, from: out.extent)
    }
}
