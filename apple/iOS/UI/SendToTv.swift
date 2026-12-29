import AVFoundation
import SwiftUI

// A playlist that's on this phone, sent to RiggyIPTV on a TV: its code is scanned, and nothing has to be typed with a remote.

/// The way in, on the Playlists page.
struct SendPanel: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 13) {
                IconPlate(icon: "tv")
                Text("Send to your TV").font(.wide(16, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
            }
            Text("Is RiggyIPTV on your TV too? Open Playlists there, choose “Add from phone”, and scan the code it shows. There's nothing to type with the remote, and your favourites come along.")
                .font(.system(size: 14)).foregroundColor(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Button { Knock.light(); model.sending = AppModel.Sending() } label: { Label("Scan the TV's code", systemImage: "qrcode.viewfinder") }.buttonStyle(PillButtonStyle(primary: true))
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).lacquer(22)
    }
}

/// First the camera, unless a link has brought the TV along; then which playlist; then it's sent.
struct SendSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var tv: Pairing.Television?
    @State private var chosen = ""
    @State private var along = true
    @State private var busy = false
    @State private var error: String?
    @State private var sent: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                RoundGlass(icon: "xmark", label: "Close", size: 40) { dismiss() }
            }
            .padding(.horizontal, 16).padding(.top, 14)
            if let sent { done(sent) } else if let tv { choice(tv) } else { ScanPage { found in withAnimation(.easeOut(duration: 0.25)) { tv = found } } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(FilmBackground())
        .onAppear(perform: choose)
        .interactiveDismissDisabled(busy)
    }

    /// The playlist that's in use, unless it can't be sent.
    private func choose() {
        guard chosen.isEmpty else { return }
        let some = model.playlists.filter { $0.type != .m3uFile }
        chosen = (some.first(where: { $0.id == model.settings.activePlaylistId }) ?? some.first)?.id ?? ""
    }

    private func choice(_ tv: Pairing.Television) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Send to this TV").font(.wide(24, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
                    Text("The same code is on the TV's screen:").font(.system(size: 15.5)).foregroundColor(Theme.muted)
                    Text(tv.code).font(.wide(20, .bold)).monospacedDigit().foregroundStyle(Theme.metalText).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 2)
                }
                if model.playlists.isEmpty {
                    Text("There's no playlist on this phone yet. Add one first, then scan the TV's code again.").font(.system(size: 15.5)).foregroundColor(Theme.muted).lineSpacing(2)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(model.playlists.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 17) }
                            row(p)
                        }
                    }
                    .lacquer(20)
                    if let p = model.playlists.first(where: { $0.id == chosen }), case let n = model.favourites(in: p).count, n > 0 {
                        HStack(spacing: 14) {
                            Image(systemName: "heart.fill").font(.system(size: 17)).foregroundColor(along ? Theme.accentBright : Theme.dim)
                            Text(n == 1 ? "Your favourite comes along" : "Your \(n) favourites come along").font(.system(size: 16)).foregroundColor(.white)
                            Spacer(minLength: 6)
                            Toggle("", isOn: $along).labelsHidden().tint(Theme.accent).accessibilityLabel("Favourites come along")
                        }
                        .padding(.horizontal, 17).frame(minHeight: 56).lacquer(20)
                    }
                    if let error {
                        HStack(alignment: .top, spacing: 11) { Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.amber); Text(error).foregroundColor(.white).fixedSize(horizontal: false, vertical: true) }.font(.system(size: 15))
                    }
                    if busy {
                        HStack(spacing: 12) { ProgressView().tint(.white); Text("Sending…").font(.system(size: 16, weight: .medium)).foregroundColor(.white) }.frame(maxWidth: .infinity, minHeight: 52).lacquer(15)
                    } else {
                        BigButton(icon: "paperplane.fill", title: "Send to the TV") { send(tv) }.disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.5 : 1)
                    }
                    Text("The login is encrypted on this phone for that TV alone. Nobody on the way can read it.").font(.system(size: 13)).foregroundColor(Theme.dim).lineSpacing(2)
                }
            }
            .padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 40)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
    }

    private func row(_ p: Playlist) -> some View {
        let file = p.type == .m3uFile, on = p.id == chosen
        return Button { Knock.chosen(); chosen = p.id; error = nil } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.system(size: 16.5, weight: .medium)).foregroundColor(file ? Theme.dim : .white).lineLimit(1)
                    Text(file ? "Added from a file, so it can't be sent" : p.type.label).font(.system(size: 13)).foregroundColor(Theme.dim)
                }
                Spacer(minLength: 8)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 21)).foregroundColor(on ? Theme.accentBright : Theme.dim.opacity(file ? 0.3 : 0.8))
            }
            .padding(.horizontal, 17).padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
        }
        .buttonStyle(RowPress()).disabled(file || busy)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func done(_ name: String) -> some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(systemName: "checkmark").font(.system(size: 30, weight: .bold)).foregroundColor(.white).frame(width: 78, height: 78).background(Circle().fill(Theme.accent)).shadow(color: Theme.accent.opacity(0.5), radius: 20)
            Text("On its way").font(.wide(24, .bold)).foregroundColor(.white).padding(.top, 6)
            Text("\(name) appears on the TV by itself within half a minute. Leave its “Add from phone” page open until then.")
                .font(.system(size: 16)).foregroundColor(Theme.muted).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: 340)
            Button("Done") { dismiss() }.buttonStyle(PillButtonStyle(primary: true)).padding(.top, 10)
            Spacer(minLength: 0); Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func send(_ tv: Pairing.Television) {
        guard let p = model.playlists.first(where: { $0.id == chosen }) else { return }
        busy = true; error = nil
        Task {
            let wrong = await model.send(p, to: tv, favourites: along)
            busy = false
            if let wrong { Knock.failed(); withAnimation { error = wrong } } else { Knock.done(); withAnimation(.easeOut(duration: 0.25)) { sent = p.name } }
        }
    }
}

/// The camera looks for the code that a TV shows.
private struct ScanPage: View {
    let found: (Pairing.Television) -> Void
    private enum Eye { case asking, open, closed, none }
    @State private var eye = Eye.asking
    @State private var other = false
    @Environment(\.openURL) private var openURL

    init(found: @escaping (Pairing.Television) -> Void) { self.found = found }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Text("Scan the TV's code").font(.wide(24, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
                Text("On the TV: Playlists, then “Add from phone”.").font(.system(size: 16)).foregroundColor(Theme.muted)
            }
            .multilineTextAlignment(.center)
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.hex(0x090708))
                switch eye {
                case .open: CodeScanner { read($0) }.clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                case .asking: ProgressView().tint(.white)
                case .closed: note("camera.fill", "RiggyIPTV may not use the camera yet.", "Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
                case .none: note("camera.fill", "There's no camera on this device.", nil) {}
                }
                if eye == .open { Corners().stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 4, lineCap: .round)).padding(38).allowsHitTesting(false) }
            }
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.9))
            .aspectRatio(1, contentMode: .fit).frame(maxWidth: 420, maxHeight: 420)
            Text(other ? "That's another code. The right one is on the TV's “Add from phone” page." : "Hold the phone so that the whole code is in the frame.")
                .font(.system(size: 14.5)).foregroundColor(other ? Theme.amber : Theme.dim).multilineTextAlignment(.center).lineSpacing(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 4)
        .task { await look() }
    }

    private func note(_ icon: String, _ text: String, _ button: String?, _ act: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 30)).foregroundColor(Theme.dim)
            Text(text).font(.system(size: 16)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
            if let button { Button(button, action: act).buttonStyle(PillButtonStyle(primary: true)) }
        }
        .padding(24)
    }

    private func look() async {
        guard AVCaptureDevice.default(for: .video) != nil else { eye = .none; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: eye = .open
        case .notDetermined: eye = await AVCaptureDevice.requestAccess(for: .video) ? .open : .closed
        default: eye = .closed
        }
    }

    private func read(_ text: String) {
        if let tv = Pairing.television(text) { Knock.done(); found(tv) } else if !other { withAnimation { other = true } }
    }

    /// Only the corners of a frame.
    private struct Corners: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path(); let l: CGFloat = 30, k: CGFloat = 14
            let corners: [(CGPoint, CGFloat, CGFloat)] = [(CGPoint(x: r.minX, y: r.minY), 1, 1), (CGPoint(x: r.maxX, y: r.minY), -1, 1), (CGPoint(x: r.maxX, y: r.maxY), -1, -1), (CGPoint(x: r.minX, y: r.maxY), 1, -1)]
            for (c, dx, dy) in corners {
                p.move(to: CGPoint(x: c.x + dx * l, y: c.y))
                p.addLine(to: CGPoint(x: c.x + dx * k, y: c.y))
                p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + dy * k), control: c)
                p.addLine(to: CGPoint(x: c.x, y: c.y + dy * l))
            }
            return p
        }
    }
}

/// The camera's picture, and what the QR codes in it say.
private struct CodeScanner: UIViewRepresentable {
    let read: (String) -> Void
    func makeCoordinator() -> Reader { Reader(read) }
    func makeUIView(context: Context) -> Finder { let v = Finder(); v.backgroundColor = .black; v.picture.videoGravity = .resizeAspectFill; context.coordinator.start(in: v); return v }
    func updateUIView(_ v: Finder, context: Context) {}
    static func dismantleUIView(_ v: Finder, coordinator: Reader) { coordinator.stop() }

    final class Finder: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var picture: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        /// Upright, whichever way the phone is held.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let c = picture.connection, let way = window?.windowScene?.interfaceOrientation else { return }
            if #available(iOS 17.0, *) {
                let angle: CGFloat = way == .landscapeRight ? 0 : way == .landscapeLeft ? 180 : way == .portraitUpsideDown ? 270 : 90
                if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
            } else if c.isVideoOrientationSupported { c.videoOrientation = AVCaptureVideoOrientation(rawValue: way.rawValue) ?? .portrait }
        }
    }

    final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        private let read: (String) -> Void
        private let session = AVCaptureSession(), queue = DispatchQueue(label: "riggy.scan")
        private var last = ""
        init(_ read: @escaping (String) -> Void) { self.read = read }

        func start(in v: Finder) {
            v.picture.session = session
            queue.async { [session, weak self, weak v] in
                guard let self, let eye = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: eye) else { return }
                session.beginConfiguration()
                // What's playing goes on.
                session.automaticallyConfiguresApplicationAudioSession = false
                if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
                let out = AVCaptureMetadataOutput()
                guard session.canAddInput(input), session.canAddOutput(out) else { session.commitConfiguration(); return }
                session.addInput(input); session.addOutput(out)
                out.setMetadataObjectsDelegate(self, queue: .main)
                if out.availableMetadataObjectTypes.contains(.qr) { out.metadataObjectTypes = [.qr] }
                session.commitConfiguration()
                // The TV is across the room.
                if (try? eye.lockForConfiguration()) != nil { eye.videoZoomFactor = min(2, eye.maxAvailableVideoZoomFactor); eye.unlockForConfiguration() }
                session.startRunning()
                DispatchQueue.main.async { v?.setNeedsLayout() }
            }
        }
        func stop() { queue.async { [session] in session.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, text != last else { return }
            last = text
            read(text)
        }
    }
}
