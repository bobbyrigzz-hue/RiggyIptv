import SwiftUI
import UniformTypeIdentifiers

// Settings and everything reached from there.

/// A choice between a few words, side by side.
struct Segments<V: Hashable>: View {
    let options: [(V, String)]
    let chosen: V
    let pick: (V) -> Void
    @Namespace private var space
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { v, name in
                let on = v == chosen
                Button { guard !on else { return }; Knock.chosen(); withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { pick(v) } } label: {
                    Text(name).font(.system(size: 14.5, weight: .semibold)).foregroundColor(on ? .white : Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background { if on { Chosen(radius: 11, light: false).matchedGeometryEffect(id: "seg", in: space) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.hex(0x090708)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.8))
    }
}

/// An icon on a small plate of dark metal.
struct IconPlate: View {
    let icon: String
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.44, weight: .medium)).foregroundStyle(Theme.metalText)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(LinearGradient(colors: [Theme.hex(0x35302F), Theme.hex(0x1A1716)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
            .accessibilityHidden(true)
    }
}

private struct SettingRow<Side: View>: View {
    let icon: String
    let title: String
    var detail = ""
    @ViewBuilder var side: Side
    var body: some View {
        // (Beside the menu there's little room: the words have all of it that's left.)
        HStack(spacing: 12) {
            IconPlate(icon: icon)
            VStack(alignment: .leading, spacing: 2.5) {
                Text(title).font(.system(size: 16.5, weight: .medium)).foregroundColor(.white)
                if !detail.isEmpty { Text(detail).font(.system(size: 13)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            side
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(minHeight: 62)
        .contentShape(Rectangle())
    }
}

/// Rows that belong together, on one panel.
private struct SettingGroup<C: View>: View {
    var title = ""
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty { Text(title).font(.wide(15, .bold)).foregroundColor(.white).padding(.leading, 6).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 0) { content }.lacquer(20)
        }
    }
}

private struct RowLine: View { var body: some View { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 62) } }

private struct Chevron: View { var body: some View { Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.dim) } }

struct SettingsScreen: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.road) private var road
    @State private var erasing = false
    @State private var newLink = false
    @State private var clearing: String?

    var body: some View {
        SoftScroll {
            // Only what's on the screen is made: the page opens at once, however long it has become.
            LazyVStack(alignment: .leading, spacing: 28) {
                SettingGroup {
                    go(.playlists, model.activePlaylist?.name ?? "Add your first playlist")
                    RowLine()
                    if let p = model.activePlaylist { update(p); RowLine() }
                    if (model.live.value?.groups.count ?? 0) >= 10 || model.lands != nil {
                        Button { Knock.light(); model.choosingLands = true } label: { SettingRow(icon: "globe", title: "Countries", detail: model.lands.map(Lands.words) ?? "Channels, movies and series from everywhere") { Chevron() } }.buttonStyle(RowPress())
                        RowLine()
                    }
                    go(.recent, "Everything you've watched")
                    RowLine()
                    go(.vpn, model.vpn == .active ? "On" : model.vpn == .none ? "Off" : "Not known")
                }
                looks
                watching
                saving
                speech
                SettingGroup(title: "Family") {
                    NavigationLink { CategoriesScreen().screenBackground() } label: {
                        SettingRow(icon: "lock.fill", title: "Categories and PIN", detail: "Hide what you don't use, lock what's not for children") { Chevron() }
                    }
                    .buttonStyle(RowPress())
                }
                outside
                yours
                SettingGroup(title: "Help and about") {
                    NavigationLink { CheckupScreen().screenBackground() } label: {
                        SettingRow(icon: "speedometer", title: "Check the connection", detail: "Finds out whether it's your internet, your provider or your subscription") { Chevron() }
                    }
                    .buttonStyle(RowPress())
                    RowLine()
                    CopyReport { copied in
                        SettingRow(icon: copied ? "checkmark" : "doc.on.doc", title: copied ? "Copied. Now paste it in a message." : "Copy the playback report", detail: "Something didn't play well? This is what the player noted about the last channels and films. There's no address and no login in it.") { EmptyView() }
                    }
                    .buttonStyle(RowPress())
                    RowLine()
                    Link(destination: Stars.write) {
                        SettingRow(icon: "star", title: "Rate RiggyIPTV", detail: "A few words in the App Store help others to find it") { EmptyView() }
                    }
                    .buttonStyle(RowPress())
                    RowLine()
                    ShareLink(item: Stars.page) {
                        SettingRow(icon: "square.and.arrow.up", title: "Tell a friend", detail: "Sends the link to the app") { EmptyView() }
                    }
                    .buttonStyle(RowPress())
                    RowLine()
                    NavigationLink { LicencesScreen().screenBackground() } label: {
                        SettingRow(icon: "shippingbox", title: "Open-source software", detail: "The work of others that's in the app") { Chevron() }
                    }
                    .buttonStyle(RowPress())
                }
                privacy
                VStack(spacing: 8) {
                    Image("logo").resizable().scaledToFit().frame(width: 44, height: 44).shadow(color: Theme.accent.opacity(0.4), radius: 12)
                    Text("Version \(AppInfo.version) (\(AppInfo.build))").font(.system(size: 13)).monospacedDigit().foregroundColor(Theme.dim)
                }
                .frame(maxWidth: .infinity).padding(.top, 4)
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 44)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .alert("Erase everything?", isPresented: $erasing) {
            Button("Erase", role: .destructive) { model.eraseEverything() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("All playlists, logins, favourites and history will be removed from this device.") }
        .alert("Make a new phone link?", isPresented: $newLink) {
            Button("Make new link") { model.resetPhoneLink() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The current QR code and device code will stop working.") }
        .confirmationDialog(clearing == "history" ? "Clear your watch history?" : "Clear your favourites?", isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }), titleVisibility: .visible) {
            Button("Clear", role: .destructive) { if clearing == "history" { model.clearHistory() } else { model.clearFavourites() }; clearing = nil }
        }
    }

    /// Everything the provider has, fetched anew.
    private func update(_ p: Playlist) -> some View {
        let file = p.type == .m3uFile
        let since = model.updatedAt.map { "Last updated \(Fmt.when($0, use24h: model.settings.use24h))" } ?? "Channels, movies, series and the TV guide"
        return Button { Knock.done(); model.updateContent() } label: {
            SettingRow(icon: "arrow.clockwise", title: "Update content",
                       detail: file ? "\(p.name) was added from a file. To change what's in it, add the newer file." : model.updating ? "Getting everything from \(p.name)…" : since) {
                if model.updating { ProgressView().tint(.white) }
            }
        }
        .buttonStyle(RowPress()).disabled(file || model.updating)
        .accessibilityHint("Gets the newest channels, movies, series and TV guide")
    }

    @ViewBuilder private func go(_ s: AppSection, _ detail: String) -> some View {
        let row = SettingRow(icon: s.icon, title: s.title, detail: detail) { Chevron() }
        // In the Simple list one page stands over the other, and a swipe goes back to this one.
        Button { Knock.light(); if let road { road.open(.aside(s)) } else { model.section = s } } label: { row }.buttonStyle(RowPress())
    }

    // MARK: how it looks

    private var looks: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Look").font(.wide(15, .bold)).foregroundColor(.white).padding(.leading, 6).accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 9) {
                ForEach(AppLayout.allCases, id: \.self) { l in
                    LayoutChoice(layout: l, on: model.settings.layout == l) {
                        // Straight to Home, to see the new layout.
                        if model.settings.layout != l { model.setLayout(l); model.section = .home }
                    }
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            Text("\(model.settings.layout.label): \(model.settings.layout.about)").font(.system(size: 13)).foregroundColor(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6).padding(.bottom, 4)
            VStack(spacing: 0) {
                SettingRow(icon: "textformat", title: "Tidy names", detail: "Flags and a small 4K mark instead of codes") {
                    Toggle("", isOn: Binding(get: { model.settings.tidyNames }, set: { model.setTidyNames($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Tidy names")
                }
                RowLine()
                SettingRow(icon: "light.max", title: "Room light", detail: "The picture that's playing lights the page around it") {
                    Toggle("", isOn: Binding(get: { model.settings.roomLight }, set: { model.setRoomLight($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Room light")
                }
                RowLine()
                SettingRow(icon: "clock", title: "24-hour clock") {
                    Toggle("", isOn: Binding(get: { model.settings.use24h }, set: { model.setUse24h($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("24-hour clock")
                }
            }
            .lacquer(20)
        }
    }

    // MARK: watching

    private var watching: some View {
        SettingGroup(title: "Watching") {
            SettingRow(icon: "forward.end", title: "Play next episode") {
                Toggle("", isOn: Binding(get: { model.settings.autoplayNext }, set: { model.setAutoplayNext($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Play next episode")
            }
            RowLine()
            SettingRow(icon: "speaker.wave.2", title: "Even volume", detail: "Loud and quiet channels, films and adverts play equally loud") {
                Toggle("", isOn: Binding(get: { model.settings.evenSound }, set: { model.setEvenSound($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Even volume")
            }
            RowLine()
            SettingRow(icon: "headphones", title: "Keep listening", detail: "The sound goes on when you lock your \(phone)") {
                Toggle("", isOn: Binding(get: { model.settings.listens }, set: { model.setListens($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Keep listening")
            }
            RowLine()
            SettingRow(icon: "tv", title: "Open last channel", detail: "Like a television: what was on last is on again") {
                Toggle("", isOn: Binding(get: { model.settings.openLast }, set: { model.setOpenLast($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Open last channel")
            }
            RowLine()
            Button { Knock.light(); model.tvHelp = true } label: { SettingRow(icon: "airplayvideo", title: "Watch on your TV", detail: "What you play fills the TV, and your \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") is the remote") { Chevron() } }.buttonStyle(RowPress())
            RowLine()
            guideTimes
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(icon: "play.tv", title: "Player", detail: "Ours changes channel quickest and has picture in picture. Try Standard only if something won't play.") { EmptyView() }
                Segments(options: [(PlayerEngine.riggy, "RiggyIPTV"), (.standard, "Standard")], chosen: model.settings.playerEngine == .standard ? .standard : .riggy) { model.setPlayerEngine($0) }
                    .padding(.horizontal, 14).padding(.bottom, 15)
            }
            RowLine()
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(icon: "dot.radiowaves.left.and.right", title: "Live stream format", detail: "Try HLS if channels stutter or don't start.") { EmptyView() }
                Segments(options: LiveFormat.allCases.map { ($0, $0.label) }, chosen: model.settings.liveFormat) { model.setLiveFormat($0) }
                    .padding(.horizontal, 14).padding(.bottom, 15)
            }
        }
    }

    private var saving: some View {
        SettingGroup(title: "Downloads") {
            SettingRow(icon: "antenna.radiowaves.left.and.right", title: "On mobile data too", detail: "When this is off, downloads wait for Wi-Fi") {
                Toggle("", isOn: Binding(get: { model.settings.savesOnMobile }, set: { model.setSavesOnMobile($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Download on mobile data")
            }
            RowLine()
            SettingRow(icon: "trash", title: "Delete watched", detail: "A day after you've watched a download to the end") {
                Toggle("", isOn: Binding(get: { model.settings.clearsWatched }, set: { model.setClearsWatched($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("Delete watched downloads")
            }
            RowLine()
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(icon: "forward.end", title: "Next episodes by themselves", detail: "When you watch a downloaded episode, this many of the next ones are downloaded too. Also new ones, when they come out.") { EmptyView() }
                Segments(options: [(0, "Off"), (1, "1"), (2, "2"), (3, "3")], chosen: model.settings.keepsNext) { model.setKeepsNext($0) }
                    .padding(.horizontal, 14).padding(.bottom, 15)
            }
            RowLine()
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(icon: "arrow.down.circle", title: "Connections for downloads", detail: lanes) { EmptyView() }
                Segments(options: (0...Lanes.most).map { ($0, $0 == 0 ? "Auto" : "\($0)") }, chosen: model.settings.lanes) { model.setLanes($0) }
                    .padding(.horizontal, 14).padding(.bottom, 15)
            }
        }
    }

    private var lanes: String {
        let n = model.connections, had = n == 0 ? "" : n == 1 ? " Your subscription has one." : " Your subscription has \(n)."
        return "More at the same time are faster. Auto uses what your subscription has to spare." + had + (n == 1 ? " Your provider may refuse more." : "")
    }

    // MARK: Siri and the iPhone's search

    private var phone: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    private var outside: some View {
        SettingGroup(title: "Siri and search") {
            Button { Knock.light(); if let u = URL(string: "shortcuts://") { UIApplication.shared.open(u) } } label: {
                SettingRow(icon: "waveform", title: "Ask Siri", detail: "Say “Watch \(model.toldToSiri) on Riggy”, or “Carry on watching on Riggy”. In the Shortcuts app you can put it on a button.") { Chevron() }
            }
            .buttonStyle(RowPress())
            RowLine()
            SettingRow(icon: "magnifyingglass", title: "\(phone) search", detail: "It finds your favourites and downloads from the Home Screen. What you've locked it doesn't.") {
                Toggle("", isOn: Binding(get: { model.settings.inPhoneSearch }, set: { model.setInPhoneSearch($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("\(phone) search")
            }
        }
    }

    // MARK: subtitles and languages

    private var speech: some View {
        SettingGroup(title: "Subtitles and language") {
            SettingRow(icon: "captions.bubble", title: "Subtitles", detail: "Off until you turn them on in the player. For that film or series they then stay on.") { EmptyView() }
            VStack(spacing: 10) {
                ZStack {
                    LinearGradient(colors: [Theme.hex(0x39404D), Theme.hex(0x7C6A5E), Theme.hex(0x2A2426)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Words(text: "Is anybody there?", size: 21 * model.settings.words.times, boxed: model.settings.wordsBoxed)
                }
                .frame(height: 96).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.8))
                .animation(.easeOut(duration: 0.2), value: model.settings.words)
                Segments(options: WordSize.allCases.map { ($0, $0.label) }, chosen: model.settings.words) { model.setWords($0) }
                Segments(options: [(false, "Black outline"), (true, "Dark box")], chosen: model.settings.wordsBoxed) { model.setWordsBoxed($0) }
            }
            .padding(.horizontal, 14).padding(.bottom, 15)
            RowLine()
            if model.settings.soundIn.isEmpty {
                SettingRow(icon: "waveform", title: "Language", detail: "When a film or channel has several, choose one in the player. The next one then begins in it too.") { EmptyView() }
            } else {
                let language = Languages.name(model.settings.soundIn)
                SettingRow(icon: "waveform", title: "Language: \(language)", detail: "Whatever has several languages begins in \(language).") {
                    Button("Reset") { Knock.light(); withAnimation(.easeOut(duration: 0.2)) { model.setSoundIn("") } }
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.accentBright).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Begin as it's sent")
                }
            }
        }
    }

    /// The whole guide earlier or later, for providers whose times are wrong.
    @ViewBuilder private var guideTimes: some View {
        if let p = model.activePlaylist {
            let shift = p.guideShift
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(icon: "calendar.badge.clock", title: "TV guide times", detail: guideSays) { EmptyView() }
                HStack(spacing: 10) {
                    step("minus", "Half an hour earlier") { model.moveGuide(to: shift - 30) }.disabled(shift <= -720)
                    Text(shift == 0 ? "Not moved" : Fmt.shift(shift)).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 42)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.hex(0x090708)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.8))
                    step("plus", "Half an hour later") { model.moveGuide(to: shift + 30) }.disabled(shift >= 720)
                }
                .padding(.horizontal, 14).padding(.bottom, 15)
            }
            RowLine()
        }
    }

    /// What the guide says is on somewhere, to compare it with what is.
    private var guideSays: String {
        guard let e = model.guideExample else { return "If the guide says everything too early or too late, move it here." }
        let from = Fmt.clock(e.now.start, use24h: model.settings.use24h), to = Fmt.clock(e.now.stop, use24h: model.settings.use24h)
        return "\(e.channel) now: \(e.now.title), \(from) to \(to). Not what's on? Move the guide."
    }

    private func step(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button { Knock.chosen(); act() } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundColor(.white).frame(width: 54, height: 42)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel2)).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8))
                .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle()).accessibilityLabel(label)
    }

    // MARK: what's kept

    private var yours: some View {
        SettingGroup(title: "Your data") {
            SettingRow(icon: "ipad", title: "My other devices", detail: "Your playlists are offered on your other iPhones and iPads, and what you've begun here goes on there. It takes the way through your iCloud Keychain, which only you can read.") {
                Toggle("", isOn: Binding(get: { model.settings.withOthers }, set: { model.setWithOthers($0) })).labelsHidden().tint(Theme.accent).accessibilityLabel("My other devices")
            }
            RowLine()
            Button { clearing = "history" } label: { SettingRow(icon: "clock.arrow.circlepath", title: "Clear watch history") { EmptyView() } }.buttonStyle(RowPress())
            RowLine()
            Button { clearing = "favourites" } label: { SettingRow(icon: "heart.slash", title: "Clear favourites") { EmptyView() } }.buttonStyle(RowPress())
            RowLine()
            Button { newLink = true } label: {
                SettingRow(icon: "iphone.gen3.radiowaves.left.and.right", title: "Make a new phone link", detail: "Code now: \(model.pairing.deviceCode). Do this if you shared it with someone who shouldn't have it.") { EmptyView() }
            }
            .buttonStyle(RowPress())
            RowLine()
            Button { erasing = true } label: { SettingRow(icon: "trash", title: "Erase everything", detail: "Playlists, logins, favourites and history") { EmptyView() } }.buttonStyle(RowPress())
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Privacy").font(.wide(15, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
            Text("There's no account, no analytics, no ads and no tracking. Playlists, logins, favourites and history are stored on this device, encrypted. When you change to a new one they come along with your own backup, and the key to them with your iCloud Keychain. That's also how your playlists, and what you've begun to watch, get to your other iPhones and iPads, unless you turn it off. Only you can read what's in there.")
            Text("RiggyIPTV connects only to your provider, the TV guide address you use and, for “Add from another phone” and “Send to your TV”, the ntfy.sh relay, which only ever sees encrypted messages. “Check the connection” fetches a test file from Apple.")
            Text("RiggyIPTV doesn't provide any channels or content.")
        }
        .font(.system(size: 13.5)).foregroundColor(Theme.dim).lineSpacing(2.5).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 6)
    }
}

/// A small picture of a layout, to choose it by.
private struct LayoutChoice: View {
    let layout: AppLayout
    let on: Bool
    let pick: () -> Void
    var body: some View {
        Button { Knock.chosen(); pick() } label: {
            VStack(spacing: 10) {
                Group { switch layout { case .modern: modern; case .classic: classic; case .list: list } }
                    .frame(height: 152).frame(minWidth: 0, maxWidth: .infinity).clipped()
                    .background(FilmBackground().ignoresSafeArea(edges: []))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
                Text(layout.label).font(.system(size: 14, weight: .semibold)).foregroundColor(on ? .white : Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(8).padding(.bottom, 3)
            .background { if on { Chosen(radius: 20, light: false) } else { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.lacquer) } }
            .overlay { if on { MetalEdge(radius: 20) } else { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.8) } }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityElement(children: .ignore).accessibilityLabel(layout.label)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func art(_ n: String, _ r: CGFloat) -> some View {
        LivingPicture(name: n, plays: false).clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.6))
    }

    private var modern: some View {
        HStack(spacing: 7) {
            VStack(spacing: 7) {
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3).fill(i == 0 ? AnyShapeStyle(Theme.selected) : AnyShapeStyle(.white.opacity(0.22))).frame(width: 11, height: 11)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 10).padding(.horizontal, 6).frame(maxHeight: .infinity).background(Color.black.opacity(0.5))
            VStack(spacing: 6) { art("lens", 7); art("reel", 7); art("tv", 7) }.padding(.vertical, 9).padding(.trailing, 9)
        }
    }

    private var classic: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                art("tv", 6).frame(width: 36, height: 36).opacity(0.65)
                art("lens", 9).frame(width: 58, height: 58)
                art("reel", 6).frame(width: 36, height: 36).opacity(0.65)
            }
            Capsule().fill(.white.opacity(0.8)).frame(width: 44, height: 5)
            VStack(spacing: 5) { ForEach(0..<2, id: \.self) { _ in RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.13)).frame(height: 13) } }.padding(.horizontal, 14)
        }
        .padding(.vertical, 8)
    }

    private var list: some View {
        VStack(spacing: 5) {
            LivingPicture(name: "tv", plays: false).frame(height: 54).clipped()
            Capsule().fill(.white.opacity(0.8)).frame(width: 30, height: 4).padding(.vertical, 2)
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3).fill(i == 1 ? AnyShapeStyle(Theme.selected) : AnyShapeStyle(.white.opacity(0.13))).frame(height: 11)
                    .overlay(alignment: .trailing) { Capsule().fill(.white.opacity(0.45)).frame(width: 8, height: 3).padding(.trailing, 4) }
                    .padding(.horizontal, 6)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: VPN

struct VpnScreen: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        let on = model.vpn == .active
        SoftScroll {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    LivingPicture(name: "shield").frame(width: 210, height: 210)
                        .mask(RadialGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: 108))
                        .saturation(on ? 1 : 0.35).accessibilityHidden(true)
                    HStack(spacing: 9) {
                        Circle().fill(on ? Theme.green : Theme.amber).frame(width: 9, height: 9).shadow(color: on ? Theme.green : Theme.amber, radius: 5)
                        Text(on ? "Your VPN is on" : model.vpn == .none ? "No VPN is on" : "Can't tell if a VPN is on").font(.wide(20, .bold)).foregroundColor(.white)
                    }
                    Text(on ? "Your connection goes through it, so your provider and network can't see what you watch." : "With one, your internet provider can't see which servers you connect to.")
                        .font(.system(size: 15.5)).foregroundColor(Theme.muted).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: 380)
                    Button("Check again") { model.refreshVpn() }.buttonStyle(PillButtonStyle()).padding(.top, 6)
                }
                SettingGroup(title: "VPN apps in the App Store") {
                    ForEach(Array(VpnApps.known.enumerated()), id: \.element.id) { i, app in
                        if i > 0 { RowLine() }
                        Button { Knock.light(); if let u = app.searchUrl { openURL(u) } } label: {
                            SettingRow(icon: "lock.shield", title: app.name, detail: app.note) {
                                Text("Get").font(.system(size: 14.5, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 16).frame(height: 34)
                                    .background(Capsule().fill(Theme.panel2)).overlay(Capsule().strokeBorder(Theme.metal, lineWidth: 0.8))
                            }
                        }
                        .buttonStyle(RowPress())
                    }
                }
                Text("Prices and free plans change, so check them in the App Store. RiggyIPTV isn't paid by any VPN company. Apple only tells apps whether a VPN is on, not which one or where.")
                    .font(.system(size: 13)).foregroundColor(Theme.dim).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            }
            .padding(.horizontal, 14).padding(.bottom, 40)
            .frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .onAppear { model.refreshVpn() }
    }
}

// MARK: playlists

/// Fine horizontal scratches, like a brushed metal card.
struct BrushedMetal: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.hex(0x2F2A2A), Theme.hex(0x171415), Theme.hex(0x0C0A0B), Theme.hex(0x1D1919)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { ctx, size in
                var seed: UInt64 = 88172645463325252
                func next() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 10_000) / 10_000 }
                var y = 0.0
                while y < size.height {
                    let a = next(), x = next() * size.width * 0.5
                    ctx.fill(Path(CGRect(x: x, y: y, width: size.width * (0.4 + next() * 0.6), height: 0.5)), with: .color(a > 0.5 ? .white.opacity(a * 0.055) : .black.opacity(a * 0.30)))
                    y += 1
                }
            }
            RadialGradient(colors: [Theme.accent.opacity(0.20), .clear], center: .init(x: 1, y: 0), startRadius: 0, endRadius: 260)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct PlaylistsScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var throwing: Playlist?

    var body: some View {
        SoftScroll {
            VStack(alignment: .leading, spacing: 24) {
                if model.playlists.isEmpty {
                    VStack(spacing: 8) {
                        LivingPicture(name: "card").frame(width: 230, height: 210)
                            .mask(RadialGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: 116)).accessibilityHidden(true)
                        Text("Your TV, movies and series in one place").font(.wide(21, .bold)).foregroundColor(.white).multilineTextAlignment(.center)
                        Text("Add the login or link from your TV provider and everything appears here.").font(.system(size: 16)).foregroundColor(Theme.muted).multilineTextAlignment(.center).lineSpacing(2)
                    }
                    .frame(maxWidth: .infinity)
                    ComingNote()
                    OffersNote()
                }
                ForEach(model.playlists) { p in PlaylistCard(playlist: p) { throwing = p } }
                NavigationLink { PlaylistForm(editing: nil).screenBackground() } label: {
                    HStack(spacing: 10) { Image(systemName: "plus").font(.system(size: 17, weight: .bold)); Text("Add a playlist").font(.system(size: 17, weight: .bold)) }
                        .foregroundColor(.white).frame(maxWidth: .infinity, minHeight: 52)
                        .background { if model.playlists.isEmpty { RedLacquer(radius: 15) } else { RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.lacquer) } }
                        .overlay { if !model.playlists.isEmpty { RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.metal, lineWidth: 0.8) } }
                }
                .buttonStyle(CardButtonStyle())
                if !model.playlists.isEmpty { OffersNote(); SendPanel() }
                PhonePanel()
                Text("Your logins are stored on this device, encrypted, and come along to your next one with your own backup. RiggyIPTV doesn't provide any channels or content: use playlists from a provider you have the rights to watch.")
                    .font(.system(size: 13)).foregroundColor(Theme.dim).lineSpacing(2).padding(.horizontal, 4)
            }
            .padding(.horizontal, Theme.pad).padding(.top, 8).padding(.bottom, 44)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        // What's on the other devices can take a while to come on a new one.
        .task { while !Task.isCancelled { try? await Task.sleep(nanoseconds: 9_000_000_000); if !Task.isCancelled { model.meetOthers() } } }
        .confirmationDialog("Delete \(throwing?.name ?? "this playlist")?", isPresented: Binding(get: { throwing != nil }, set: { if !$0 { throwing = nil } }), titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) { if let p = throwing { model.deletePlaylist(p) }; throwing = nil }
        } message: { Text("Its favourites and watch history are removed too.") }
    }
}

/// On a new phone: what was on the one before is there, and only the key to it is missing.
struct ComingNote: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if model.comesLater {
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
            HStack(alignment: .top, spacing: 14) {
                IconPlate(icon: "key.fill", size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your playlists are on their way").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    Text("They came with your backup, and open as soon as iCloud Keychain brings the key. If nothing happens: in Settings, tap your name, iCloud, Passwords, and turn it on.")
                        .font(.system(size: 14)).foregroundColor(Theme.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(15).lacquer(18)
            .accessibilityElement(children: .combine)
            .accessibilityHint("From your last \(device)")
            .task { while !Task.isCancelled { model.bringBack(); try? await Task.sleep(nanoseconds: 8_000_000_000) } }
        }
    }
}

/// A playlist as a membership card of black metal.
private struct PlaylistCard: View {
    @EnvironmentObject var model: AppModel
    let playlist: Playlist
    let delete: () -> Void

    var body: some View {
        let p = playlist, active = p.id == model.settings.activePlaylistId
        VStack(spacing: 13) {
            Button { if !active { Knock.done(); model.selectPlaylist(p) } } label: { face(active) }
                .buttonStyle(CardButtonStyle()).disabled(active)
                .accessibilityLabel("\(p.name)\(active ? ", in use" : ", tap to use")")
            HStack(spacing: 10) {
                if !active { Button("Use this one") { Knock.done(); model.selectPlaylist(p) }.buttonStyle(PillButtonStyle(primary: true)) }
                Button { Knock.light(); model.refreshPlaylist(p) } label: { Label("Update", systemImage: "arrow.clockwise") }.buttonStyle(PillButtonStyle())
                NavigationLink { PlaylistForm(editing: p).screenBackground() } label: { Label("Edit", systemImage: "pencil") }.buttonStyle(PillButtonStyle())
                Spacer(minLength: 0)
                Button(action: delete) { Image(systemName: "trash").font(.system(size: 16)).foregroundColor(Theme.dim).frame(width: 44, height: 42).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Delete \(p.name)")
            }
        }
    }

    private func face(_ active: Bool) -> some View {
        let p = playlist, left = p.expiresAt > 0 ? Int((Double(p.expiresAt - nowMs()) / 86_400_000).rounded(.up)) : nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image("logo").resizable().scaledToFit().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Spacer()
                if active {
                    HStack(spacing: 7) {
                        Circle().fill(Theme.hex(0xFF5A60)).frame(width: 7, height: 7).shadow(color: Theme.accentBright, radius: 5)
                        Text("In use").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    }
                }
            }
            Spacer(minLength: 12)
            Text(p.name).font(.wide(25, .bold)).foregroundStyle(Theme.metalText).lineLimit(1).minimumScaleFactor(0.6)
            HStack(alignment: .firstTextBaseline) {
                Text(p.type.label)
                Spacer()
                if let left {
                    Text(left <= 0 ? "Expired" : left <= 30 ? "\(left) day\(left == 1 ? "" : "s") left" : "Until \(XtreamParser.formatDate(p.expiresAt))")
                        .foregroundColor(left <= 7 ? Theme.accentBright : Theme.dim)
                }
            }
            .font(.system(size: 13.5)).monospacedDigit().foregroundColor(Theme.dim).padding(.top, 7)
        }
        .padding(20)
        .frame(maxWidth: .infinity).aspectRatio(1.72, contentMode: .fit)
        .background(BrushedMetal())
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .modifier(Tilting(radius: 22))
        .opacity(active ? 1 : 0.82)
    }
}

/// Adding a playlist by scanning a code with a phone.
struct PhonePanel: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let link = model.pairingLink
        VStack(alignment: .leading, spacing: 15) {
            Text("Add from another phone").font(.wide(16, .bold)).foregroundColor(.white).accessibilityAddTraits(.isHeader)
            Text("Scan the code, type the playlist there, and it appears here by itself. It's encrypted for this device.")
                .font(.system(size: 14)).foregroundColor(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            // Beside the code where there's room, below it on a narrow phone.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 20) {
                    QrCodeView(text: link).frame(width: 142, height: 142)
                    VStack(alignment: .leading, spacing: 13) { code; buttons(link) }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 16) {
                        QrCodeView(text: link).frame(width: 156, height: 156)
                        code
                        Spacer(minLength: 0)
                    }
                    buttons(link)
                }
            }
            if !model.phoneStatus.isEmpty { Text(model.phoneStatus).font(.system(size: 12)).foregroundColor(Theme.dim) }
        }
        .padding(18).lacquer(22)
        .task {
            // Look for playlists sent from a phone every 10 seconds while this panel is on screen.
            while !Task.isCancelled {
                model.checkPhonePlaylists(force: true)
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
    }

    private var code: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Device code").font(.system(size: 12.5)).foregroundColor(Theme.dim)
            // In its three parts, one below the other: easier to read out, and it always fits.
            Text(model.pairing.deviceCode.replacingOccurrences(of: "-", with: "\n")).font(.wide(19, .bold)).monospacedDigit().foregroundStyle(Theme.metalText).lineSpacing(1).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private func buttons(_ link: String) -> some View {
        HStack(spacing: 10) {
            ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") }.buttonStyle(PillButtonStyle())
            Button("Check now") { model.checkPhonePlaylists(force: true) }.buttonStyle(PillButtonStyle())
        }
        .fixedSize()
    }
}

/// Everything a provider has sent, in one go.
private struct PasteRow: View {
    let take: (ProviderText?) -> Void
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Sent to you in a message?").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                Text("Copy all of it, then tap Paste.").font(.system(size: 13.5)).foregroundColor(Theme.dim)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            PasteButton(payloadType: String.self) { s in
                let found = ProviderText.read(s.joined(separator: "\n"))
                Task { @MainActor in take(found) }
            }
            .labelStyle(.titleAndIcon).buttonBorderShape(.capsule).tint(Theme.accent)
        }
        .padding(.horizontal, 17).padding(.vertical, 12).lacquer(20)
    }
}

/// Adding or changing a playlist.
struct PlaylistForm: View {
    private enum Kind: Hashable { case xtream, m3u, file }
    private enum Box: Hashable { case name, server, user, pass, url, guide }
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let editing: Playlist?
    @State private var kind: Kind = .xtream
    @State private var name = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var url = ""
    @State private var guide = ""
    @State private var error: String?
    @State private var pickingFile = false
    @State private var loaded = false
    @State private var saved = false
    /// The password can be read instead of dots.
    @State private var seen = false
    @FocusState private var focus: Box?

    init(editing: Playlist?) { self.editing = editing }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(editing == nil ? "Add a playlist" : "Edit \(editing?.name ?? "")").font(.wide(24, .bold)).foregroundColor(.white).lineLimit(2).accessibilityAddTraits(.isHeader)
                if editing == nil {
                    Segments(options: [(Kind.xtream, "Xtream login"), (.m3u, "M3U link"), (.file, "M3U file")], chosen: kind) { kind = $0; error = nil }
                    if kind != .file { PasteRow(take: take) }
                }
                VStack(spacing: 0) {
                    switch kind {
                    case .xtream:
                        if editing == nil || editing?.type == .xtream {
                            box("Server address", "http://example.com:8080", $server, .server, url: true); line
                            box("Username", "", $username, .user); line
                            box("Password", "", $password, .pass, secure: true); line
                        }
                    case .m3u:
                        if editing == nil { box("Playlist link", "https://…", $url, .url, url: true); line }
                    case .file: EmptyView()
                    }
                    box("Name", "Optional", $name, .name); line
                    box("TV guide link", "Optional", $guide, .guide, url: true)
                }
                .lacquer(20)
                if kind == .file && editing == nil {
                    Text("Choose an .m3u file. It's copied into the app, so it keeps working if the original moves.").font(.system(size: 14)).foregroundColor(Theme.dim).lineSpacing(2)
                }
                if let error {
                    HStack(alignment: .top, spacing: 11) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.amber)
                        Text(error).foregroundColor(.white).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 15)).padding(15).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.hex(0x2A1A0C))).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.amber.opacity(0.4), lineWidth: 0.8))
                    .transition(.opacity)
                }
                if model.busy {
                    HStack(spacing: 12) { ProgressView().tint(.white); Text("Checking with your provider…").font(.system(size: 16, weight: .medium)).foregroundColor(.white) }
                        .frame(maxWidth: .infinity, minHeight: 52).lacquer(15)
                } else {
                    BigButton(icon: kind == .file && editing == nil ? "folder" : "checkmark", title: editing != nil ? "Save" : kind == .file ? "Choose file" : "Save and load", action: save)
                }
                if editing == nil { PhonePanel().padding(.top, 14) }
            }
            .padding(.horizontal, Theme.pad).padding(.top, 8).padding(.bottom, 44)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear(perform: fill)
        // What was typed is still there when the page is opened again.
        .onDisappear { if editing == nil { model.draft = saved ? nil : PlaylistDraft(link: kind == .m3u, name: name, server: server, username: username, password: password, url: url, guide: guide) } }
        // A link with all of it, put where only the address goes.
        .onChange(of: server) { s in if editing == nil, let l = XtreamUrls.parseGetPhpLink(s) { server = l.server; username = l.username; password = l.password } }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [UTType(filenameExtension: "m3u") ?? .data, UTType(filenameExtension: "m3u8") ?? .data, .plainText, .data]) { result in
            switch result {
            case .success(let u): error = model.importM3uFile(u, name: name, epgUrl: guide); if error == nil { done() }
            case .failure: error = "The file couldn't be opened."
            }
        }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.6).padding(.leading, 17) }

    private func box(_ label: String, _ hint: String, _ text: Binding<String>, _ me: Box, secure: Bool = false, url: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12.5, weight: .medium)).foregroundColor(focus == me ? .white : Theme.dim)
            HStack(spacing: 10) {
                Group {
                    if secure && !seen { SecureField("", text: text, prompt: Text(hint).foregroundColor(Theme.dim.opacity(0.6))) }
                    else { TextField("", text: text, prompt: Text(hint).foregroundColor(Theme.dim.opacity(0.6))) }
                }
                .font(.system(size: 17)).foregroundColor(.white).textFieldStyle(.plain).focused($focus, equals: me)
                .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(url ? .URL : .default)
                .submitLabel(after(me) != nil ? .next : me == .pass || me == .url ? .go : .done)
                .onSubmit { if let n = after(me) { focus = n } else if me == .pass || me == .url { save() } }
                .accessibilityLabel(label)
                if secure && !text.wrappedValue.isEmpty {
                    Button { let here = focus; seen.toggle(); if here == me { DispatchQueue.main.async { focus = me } } } label: {
                        Image(systemName: seen ? "eye.slash" : "eye").font(.system(size: 16)).foregroundColor(Theme.dim).frame(width: 34, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(seen ? "Hide the password" : "Show the password")
                }
            }
        }
        .padding(.horizontal, 17).padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture { focus = me }
        .overlay(alignment: .leading) { if focus == me { RedLight().padding(.vertical, 12) } }
    }

    /// Where the keyboard's Next leads: to what's still to be filled in.
    private func after(_ b: Box) -> Box? {
        switch b {
        case .server: return username.isBlank ? .user : password.isBlank ? .pass : nil
        case .user: return password.isBlank ? .pass : nil
        default: return nil
        }
    }

    private func take(_ found: ProviderText?) {
        guard let f = found else { Knock.light(); withAnimation { error = "There's no login or playlist link in what was copied. Copy all of what your provider sent, then try again." }; return }
        Knock.chosen()
        withAnimation {
            error = nil
            if f.link.isEmpty { kind = .xtream; server = f.server; username = f.username; password = f.password } else { kind = .m3u; url = f.link }
        }
    }

    private func done() { saved = true; dismiss() }

    private func fill() {
        guard !loaded else { return }
        loaded = true
        guard let p = editing else {
            if let d = model.draft { kind = d.link ? .m3u : .xtream; name = d.name; server = d.server; username = d.username; password = d.password; url = d.url; guide = d.guide }
            return
        }
        kind = p.type == .xtream ? .xtream : p.type == .m3uUrl ? .m3u : .file
        name = p.name; guide = p.epgUrl
        switch p.type {
        case .xtream: server = p.source; username = p.username; password = p.password
        case .m3uUrl: url = p.source
        case .m3uFile: break
        }
    }

    private func save() {
        error = nil; focus = nil
        if let p = editing, p.type != .xtream {
            model.saveDetailsOnly(p, name: name, epgUrl: guide)
            dismiss()
            return
        }
        switch kind {
        case .file: pickingFile = true
        case .xtream:
            Task {
                let e = await model.saveXtream(editing: editing, name: name, server: server, username: username, password: password, epgUrl: guide)
                withAnimation { error = e }
                if e == nil { done() }
            }
        case .m3u:
            Task {
                let e = await model.saveM3uUrl(editing: editing, name: name, url: url, epgUrl: guide)
                withAnimation { error = e }
                if e == nil { done() }
            }
        }
    }
}
