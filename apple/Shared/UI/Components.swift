import SwiftUI

// MARK: button styles (focus effects on Apple TV, press effects on iPhone)

/// List rows and rail items: red pill when focused (Apple TV) or pressed (iPhone).
struct RowButtonStyle: ButtonStyle {
    var selected = false
    func makeBody(configuration: ButtonStyleConfiguration) -> RowStyleBody { RowStyleBody(configuration: configuration, selected: selected) }

    struct RowStyleBody: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundColor(.white)
                .padding(.horizontal, Theme.tv ? 20 : 12)
                .padding(.vertical, Theme.tv ? 12 : 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: Theme.corner)
                        .fill(focused ? AnyShapeStyle(Theme.selected) : selected ? AnyShapeStyle(Theme.panel2) : AnyShapeStyle(Color.clear))
                )
                .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(focused ? Color.white.opacity(0.9) : .clear, lineWidth: 2))
                .scaleEffect(focused ? 1.02 : configuration.isPressed ? 0.98 : 1)
                .opacity(configuration.isPressed && !Theme.tv ? 0.7 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// Posters, tiles and cards: grow with a white outline when focused.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> CardStyleBody { CardStyleBody(configuration: configuration) }

    struct CardStyleBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(focused ? Color.white : .clear, lineWidth: Theme.tv ? 4 : 0))
                .shadow(color: focused ? Theme.accent.opacity(0.6) : .clear, radius: 18)
                .scaleEffect(focused ? 1.07 : configuration.isPressed ? 0.955 : 1)
                .brightness(configuration.isPressed ? 0.05 : 0)
                .animation(.easeOut(duration: 0.15), value: focused)
                .animation(.spring(response: 0.3, dampingFraction: 0.62), value: configuration.isPressed)
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    var primary = false
    var destructive = false
    /// White, for use on the red brand background.
    var light = false
    func makeBody(configuration: ButtonStyleConfiguration) -> PillStyleBody { PillStyleBody(configuration: configuration, primary: primary, destructive: destructive, light: light) }

    struct PillStyleBody: View {
        let configuration: ButtonStyleConfiguration
        let primary: Bool
        let destructive: Bool
        let light: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            #if os(iOS)
            configuration.label
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundColor(light ? Theme.hex(0x1A0508) : destructive ? Theme.red : .white)
                .padding(.horizontal, 17)
                .frame(minHeight: 42)
                .background {
                    if light { Capsule().fill(Theme.ivory) }
                    else if primary { RedLacquer(radius: 21, glow: !configuration.isPressed) }
                    else { Capsule().fill(Theme.lacquer) }
                }
                .overlay { if !primary && !light { Capsule().strokeBorder(destructive ? AnyShapeStyle(Theme.red.opacity(0.55)) : AnyShapeStyle(Theme.metal), lineWidth: 0.9) } }
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.955 : 1)
                .brightness(configuration.isPressed ? -0.05 : 0)
                .opacity(enabled ? 1 : 0.45)
                .animation(.spring(response: 0.28, dampingFraction: 0.65), value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { if $0 { Knock.light() } }
            #else
            configuration.label
                .font(Theme.bodyBold)
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundColor(focused ? Theme.bgDeep : light ? Theme.hex(0xA30A20) : destructive ? Theme.red : .white)
                .padding(.horizontal, 34)
                .padding(.vertical, 16)
                .background(Capsule().fill(
                    focused || light ? AnyShapeStyle(Color.white)
                        : primary ? AnyShapeStyle(Theme.selected) : AnyShapeStyle(Theme.panel2)))
                .overlay(Capsule().strokeBorder(destructive ? AnyShapeStyle(Theme.red.opacity(0.6)) : AnyShapeStyle(Theme.metal), lineWidth: primary || focused || light ? 0 : 1))
                .scaleEffect(focused ? 1.06 : configuration.isPressed ? 0.96 : 1)
                .opacity(enabled ? 1 : 0.45)
                .animation(.easeOut(duration: 0.15), value: focused)
            #endif
        }
    }
}

struct RoundIconButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> RoundStyleBody { RoundStyleBody(configuration: configuration) }
    struct RoundStyleBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var focused
        var body: some View {
            configuration.label
                .foregroundColor(focused ? Theme.bgDeep : .white)
                #if os(iOS)
                .background(Circle().fill(Theme.lacquer)).overlay(Circle().strokeBorder(Theme.metal, lineWidth: 0.8))
                .onChange(of: configuration.isPressed) { if $0 { Knock.light() } }
                #else
                .background(Circle().fill(focused ? Color.white : Color.black.opacity(0.55)))
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                #endif
                .scaleEffect(focused ? 1.12 : configuration.isPressed ? 0.92 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

struct InvisibleButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> ButtonStyleConfiguration.Label { configuration.label }
}

// MARK: building blocks

struct RemoteImage: View {
    let url: String
    var fit = false
    var placeholder = "photo"
    /// Shown in metal lettering while there's no picture (posters).
    var title = ""

    var body: some View {
        #if os(iOS)
        if URL(string: url) != nil, XtreamUrls.hasScheme(url) {
            GeometryReader { g in FinishedPicture(url: url, fit: fit, size: g.size) { fallback } }
        } else {
            fallback
        }
        #else
        internet
        #endif
    }

    #if os(tvOS)
    @ViewBuilder private var internet: some View {
        if let u = URL(string: url), XtreamUrls.hasScheme(url) {
            AsyncImage(url: u) { phase in
                if let img = phase.image {
                    if fit { img.resizable().scaledToFit() } else { img.resizable().scaledToFill() }
                } else {
                    fallback
                }
            }
        } else {
            fallback
        }
    }
    #endif

    @ViewBuilder private var fallback: some View {
        if title.isEmpty {
            ZStack {
                Theme.panel2
                if !placeholder.isEmpty { Image(systemName: placeholder).font(.system(size: Theme.tv ? 34 : 18)).foregroundColor(Theme.dim) }
            }
        } else {
            VStack(alignment: .leading) {
                Text(title).font(.system(size: Theme.tv ? 26 : 14, weight: .semibold)).foregroundStyle(Theme.metalText)
                    .multilineTextAlignment(.leading).lineLimit(5).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image("logo").resizable().scaledToFit().frame(width: Theme.tv ? 40 : 20, height: Theme.tv ? 40 : 20)
            }
            .padding(Theme.tv ? 20 : 11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.panel)
            .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.metal, lineWidth: 1))
        }
    }
}

struct ChannelLogo: View {
    let url: String
    var body: some View {
        RemoteImage(url: url, fit: true, placeholder: "tv")
            .padding(4)
            .frame(width: Theme.logoSize, height: Theme.logoSize)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel2))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct ScreenTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.title).foregroundColor(.white)
            if let subtitle { Text(subtitle).font(Theme.small).foregroundColor(Theme.dim) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.tv ? 14 : 8) { content }
            .padding(Theme.tv ? 28 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            #if os(iOS)
            .lacquer(20)
            #else
            .background(RoundedRectangle(cornerRadius: Theme.corner).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: Theme.corner).strokeBorder(Theme.metal, lineWidth: 1))
            #endif
    }
}

/// Lets the Apple TV remote scroll to read-only text by making the panel focusable.
struct ReadablePanel<Content: View>: View {
    let content: Content
    @FocusState private var focused: Bool
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        Panel { content }
            #if os(tvOS)
            .focusable(true)
            .focused($focused)
            .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(focused ? Theme.accentBright : .clear, lineWidth: 3))
            #endif
    }
}

struct Badge: View {
    let text: String
    var color: Color = Theme.accent
    var body: some View {
        Text(text).font(Theme.tiny).foregroundColor(.white).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color))
    }
}

struct LoadingView: View {
    var text = "Loading…"
    var body: some View {
        #if os(iOS)
        GeometryReader { g in
            VStack(spacing: 12) {
                ForEach(0..<max(3, Int(g.size.height / 72)), id: \.self) { i in
                    HStack(spacing: 12) {
                        Shimmer().frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 8) {
                            Shimmer().frame(width: max(60, g.size.width * [0.52, 0.40, 0.58, 0.46][i % 4]), height: 12).clipShape(Capsule())
                            Shimmer().frame(width: max(40, g.size.width * [0.30, 0.36, 0.24, 0.33][i % 4]), height: 9).clipShape(Capsule())
                        }
                        Spacer(minLength: 0)
                    }
                    .opacity(1 - Double(i) * 0.09)
                }
            }
            .padding(16)
        }
        .clipped()
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
        #else
        VStack(spacing: 16) {
            ProgressView().tint(.white).scaleEffect(1.6)
            Text(text).font(Theme.body).foregroundColor(Theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }
}

/// "1 channel", "57,688 channels".
func counted(_ n: Int, _ one: String, _ many: String) -> String { "\(n.formatted()) \(n == 1 ? one : many)" }

/// Says in time that the account with the provider runs out; nothing otherwise.
struct EndingNote: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let p = model.activePlaylist, let text = XtreamParser.ending(p.expiresAt) {
            Label(text, systemImage: "calendar").font(.system(size: Theme.tv ? 24 : 14, weight: .medium)).foregroundColor(Theme.amber).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MessageView: View {
    let icon: String
    let title: String
    var text: String = ""
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    /// The filmed object that goes with it (iPhone and iPad).
    var art = ""

    var body: some View {
        #if os(iOS)
        if !art.isEmpty { EmptyScene(art: art, title: title, text: text, actionTitle: actionTitle, action: action) } else { plain }
        #else
        plain
        #endif
    }

    private var plain: some View {
        VStack(spacing: 18) {
            Image(systemName: icon).font(.system(size: Theme.tv ? 60 : 40)).foregroundColor(Theme.accentBright)
            Text(title).font(Theme.heading).foregroundColor(.white).multilineTextAlignment(.center)
            if !text.isEmpty {
                Text(text).font(Theme.body).foregroundColor(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 720)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(PillButtonStyle(primary: true))
            }
        }
        .padding(Theme.pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Shows loading / error / content for a `Load` value.
struct LoadSwitch<T, Content: View>: View {
    let load: Load<T>
    var loadingText = "Loading…"
    let retry: () -> Void
    @ViewBuilder let content: (T) -> Content

    var body: some View {
        switch load {
        case .ready(let v): content(v)
        case .failed(let m): MessageView(icon: "exclamationmark.triangle.fill", title: "Couldn't load", text: m, actionTitle: "Try again", action: retry)
        case .idle, .loading: LoadingView(text: loadingText)
        }
    }
}

struct NoPlaylistView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        MessageView(icon: "list.bullet.rectangle", title: "Add a playlist to start",
                    text: "RiggyIPTV is a player: add the Xtream Codes login or M3U link from your TV provider.",
                    actionTitle: "Add a playlist", action: { model.section = .playlists }, art: "card")
    }
}

/// Group chooser used by Live TV, Movies and Series.
struct GroupList: View {
    let groups: [String]
    @Binding var selected: String
    var extra: [String] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.tv ? 8 : 4) {
                ForEach(extra + [AppModel.all] + groups, id: \.self) { g in
                    Button { selected = g } label: {
                        Text(g).font(Theme.body).lineLimit(1)
                    }
                    .buttonStyle(RowButtonStyle(selected: g == selected))
                }
            }
            .padding(.vertical, 8)
        }
    }
}

extension View {
    /// Standard screen background.
    func screenBackground() -> some View {
        #if os(iOS)
        background(FilmBackground())
        #else
        background(Theme.background.ignoresSafeArea())
        #endif
    }
}
