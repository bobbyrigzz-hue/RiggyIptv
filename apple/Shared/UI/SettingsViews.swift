import SwiftUI

struct VpnView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var helpFor: VpnApp?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                ScreenTitle(title: "VPN", subtitle: "A VPN keeps your provider and network from seeing what you watch.")
                ReadablePanel {
                    HStack(spacing: 12) {
                        VpnPill()
                        Button("Check again") { model.refreshVpn() }.buttonStyle(PillButtonStyle())
                    }
                    Text(statusText).font(Theme.body).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    Text("Apple only tells apps whether a VPN tunnel is active. It doesn't say which VPN app, server or country you're using, so RiggyIPTV can't show those.")
                        .font(Theme.small).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }

                Text("VPN apps in the App Store").font(Theme.heading).foregroundColor(.white)
                ForEach(VpnApps.known) { app in
                    Panel {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(app.name).font(Theme.bodyBold).foregroundColor(.white)
                                    if app.featured { Badge(text: "GOOD VALUE", color: Theme.green) }
                                }
                                Text(app.note).font(Theme.small).foregroundColor(Theme.dim)
                            }
                            Spacer()
                            Button("Get") { get(app) }.buttonStyle(PillButtonStyle(primary: true))
                        }
                        if helpFor?.id == app.id {
                            Text("On your Apple TV: open the App Store, choose Search, and type “\(app.name)”. Install it, sign in, and connect before opening RiggyIPTV.")
                                .font(Theme.small).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                ReadablePanel {
                    Text("Prices and free plans change, so check them in the App Store. RiggyIPTV isn't paid by any VPN company.")
                        .font(Theme.small).foregroundColor(Theme.dim)
                }
            }
            .padding(Theme.pad)
        }
        .onAppear { model.refreshVpn() }
    }

    private var statusText: String {
        switch model.vpn {
        case .active: return "Your connection is going through a VPN."
        case .none: return "No VPN is active. Your internet provider can see which servers you connect to."
        case .unknown: return "This device didn't report whether a VPN is active."
        }
    }

    private func get(_ app: VpnApp) {
        #if os(iOS)
        if let u = app.searchUrl { openURL(u) }
        #else
        helpFor = app
        #endif
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmErase = false
    @State private var confirmNewLink = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                #if os(tvOS)
                ScreenTitle(title: "Settings")
                #endif

                Panel {
                    Text("Live stream format").font(Theme.heading).foregroundColor(.white)
                    Text("For Xtream playlists. Try HLS if channels stutter or don't start.").font(Theme.small).foregroundColor(Theme.dim)
                    HStack(spacing: 10) {
                        ForEach(LiveFormat.allCases, id: \.self) { f in
                            Button(f.label) { model.setLiveFormat(f) }.buttonStyle(PillButtonStyle(primary: model.settings.liveFormat == f))
                        }
                    }
                }

                #if os(iOS)
                Panel {
                    Text("Player engine").font(Theme.heading).foregroundColor(.white)
                    Text("RiggyIPTV is our own engine: quick channel changes, HD and UHD, skipping in catch-up, and picture in picture for everything. Try Standard only if a stream won't play.").font(Theme.small).foregroundColor(Theme.dim)
                    HStack(spacing: 10) {
                        ForEach([PlayerEngine.riggy, .standard], id: \.self) { e in
                            Button(e.label) { model.setPlayerEngine(e) }.buttonStyle(PillButtonStyle(primary: model.settings.playerEngine == e))
                        }
                    }
                }
                #endif

                Panel {
                    Text("Clock").font(Theme.heading).foregroundColor(.white)
                    HStack(spacing: 10) {
                        Button("24-hour") { model.setUse24h(true) }.buttonStyle(PillButtonStyle(primary: model.settings.use24h))
                        Button("12-hour") { model.setUse24h(false) }.buttonStyle(PillButtonStyle(primary: !model.settings.use24h))
                    }
                }

                Panel {
                    Text("Playback").font(Theme.heading).foregroundColor(.white)
                    Toggle(isOn: Binding(get: { model.settings.autoplayNext }, set: { model.setAutoplayNext($0) })) {
                        Text("Play the next episode automatically").font(Theme.body).foregroundColor(.white)
                    }
                    .tint(Theme.accent)
                }

                NavigationLink { CategoryManagerView().screenBackground() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill").font(.system(size: 22)).foregroundColor(Theme.amber)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Categories & parental PIN").font(Theme.heading).foregroundColor(.white)
                            Text("Hide categories you don't use, lock adult ones behind a PIN").font(Theme.small).foregroundColor(Theme.dim)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundColor(Theme.dim)
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: Theme.corner).fill(Theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(Theme.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Panel {
                    Text("Library").font(Theme.heading).foregroundColor(.white)
                    HStack(spacing: 10) {
                        Button("Clear watch history") { model.clearHistory() }.buttonStyle(PillButtonStyle())
                        Button("Clear favourites") { model.clearFavourites() }.buttonStyle(PillButtonStyle())
                    }
                }

                Panel {
                    Text("Phone link").font(Theme.heading).foregroundColor(.white)
                    Text("Your device code is \(model.pairing.deviceCode). Make a new link if you shared the old one with someone who shouldn't have it.")
                        .font(Theme.small).foregroundColor(Theme.dim)
                    Button("Make a new phone link") { confirmNewLink = true }.buttonStyle(PillButtonStyle())
                }

                ReadablePanel {
                    Text("Privacy").font(Theme.heading).foregroundColor(.white)
                    Text("""
                    • No account. Playlists, logins, favourites and history are stored on this device, encrypted with a key kept in the Keychain.
                    • RiggyIPTV connects only to your provider, the TV guide address you use, and — for “Add from your phone” — the ntfy.sh relay, which only ever sees encrypted messages.
                    • No analytics, ads or tracking.
                    • RiggyIPTV doesn't provide any channels or content.
                    """)
                    .font(Theme.small).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }

                Panel {
                    Text("Erase everything").font(Theme.heading).foregroundColor(.white)
                    Text("Removes all playlists, logins, favourites and history from this device.").font(Theme.small).foregroundColor(Theme.dim)
                    Button("Erase everything") { confirmErase = true }.buttonStyle(PillButtonStyle(destructive: true))
                }

                Text("RiggyIPTV \(AppInfo.version) (\(AppInfo.build))").font(Theme.small).foregroundColor(Theme.dim)
            }
            .padding(Theme.pad)
        }
        .alert("Erase everything?", isPresented: $confirmErase) {
            Button("Erase", role: .destructive) { model.eraseEverything() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All playlists, logins, favourites and history will be removed from this device.")
        }
        .alert("Make a new phone link?", isPresented: $confirmNewLink) {
            Button("Make new link") { model.resetPhoneLink() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current QR code and device code will stop working.")
        }
    }
}
