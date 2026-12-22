import SwiftUI

/// Four-digit PIN pad, used to unlock locked categories or to choose a new PIN.
struct PinSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let prompt: PinPrompt
    @State private var entry = ""
    @State private var firstChoice: String?
    @State private var message = ""
    @State private var shake = false

    private var heading: String {
        if prompt.mode == .create { return firstChoice == nil ? prompt.title : "Enter the same PIN again" }
        return prompt.title
    }

    var body: some View {
        VStack(spacing: Theme.tv ? 34 : 22) {
            Image(systemName: "lock.fill").font(.system(size: Theme.tv ? 54 : 34)).foregroundColor(Theme.accentBright)
            Text(heading).font(Theme.heading).foregroundColor(.white).multilineTextAlignment(.center)
            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < entry.count ? Theme.accentBright : Color.clear)
                        .overlay(Circle().stroke(Theme.dim, lineWidth: 2))
                        .frame(width: 18, height: 18)
                }
            }
            .offset(x: shake ? 10 : 0)
            .animation(shake ? .default.repeatCount(3, autoreverses: true).speed(4) : .default, value: shake)
            Text(message).font(Theme.small).foregroundColor(Theme.amber).frame(minHeight: 18)
            VStack(spacing: 14) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]], id: \.self) { row in
                    HStack(spacing: 22) {
                        ForEach(row, id: \.self) { key in
                            if key.isEmpty {
                                Color.clear.frame(width: 72, height: 72)
                            } else {
                                Button { press(key) } label: {
                                    Text(key == "⌫" ? "" : key)
                                        .font(.system(size: 28, weight: .semibold))
                                        .overlay { if key == "⌫" { Image(systemName: "delete.left").font(.system(size: 22, weight: .semibold)) } }
                                        .frame(width: 72, height: 72)
                                }
                                .buttonStyle(RoundIconButtonStyle())
                                .accessibilityLabel(key == "⌫" ? "Delete" : key)
                            }
                        }
                    }
                }
            }
            Button("Cancel") { dismiss() }.buttonStyle(PillButtonStyle())
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }

    private func press(_ key: String) {
        message = ""
        if key == "⌫" { if !entry.isEmpty { entry.removeLast() }; return }
        guard entry.count < 4 else { return }
        entry += key
        if entry.count == 4 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { finish() } }
    }

    private func finish() {
        switch prompt.mode {
        case .check:
            if model.checkPin(entry) {
                dismiss()
                let action = prompt.onSuccess
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { action() }
            } else {
                wrong("Wrong PIN. Try again.")
            }
        case .create:
            if let first = firstChoice {
                if first == entry {
                    model.setPin(entry)
                    model.parentalUnlocked = true
                    dismiss()
                    prompt.onSuccess()
                } else {
                    firstChoice = nil
                    wrong("The PINs didn't match. Start again.")
                }
            } else {
                firstChoice = entry
                entry = ""
            }
        }
    }

    private func wrong(_ text: String) {
        message = text
        entry = ""
        shake = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { shake = false }
    }
}

/// Settings screen: parental PIN, adult auto-lock, and which categories are shown or locked.
struct CategoryManagerView: View {
    @EnvironmentObject var model: AppModel
    @State private var kind: CategoryKind = .live
    @State private var filter = ""
    @State private var confirmRemove = false

    var body: some View {
        if model.hasPin && !model.parentalUnlocked {
            MessageView(icon: "lock.fill", title: "Enter your PIN to change these settings",
                        actionTitle: "Enter PIN", action: { model.requestUnlock() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Categories & PIN")
        } else {
            manager
        }
    }

    private var manager: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                Panel {
                    Text("Parental PIN").font(Theme.heading).foregroundColor(.white)
                    Text(model.hasPin
                         ? "Locked categories stay out of sight until the PIN is entered. They lock again when you leave the app."
                         : "Set a PIN to lock categories, for example adult channels. Without a PIN nothing is locked.")
                        .font(Theme.small).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        if model.hasPin {
                            Button("Change PIN") { model.askNewPin() }.buttonStyle(PillButtonStyle())
                            Button("Remove PIN") { confirmRemove = true }.buttonStyle(PillButtonStyle(destructive: true))
                        } else {
                            Button("Set a PIN") { model.askNewPin() }.buttonStyle(PillButtonStyle(primary: true))
                        }
                    }
                    if model.hasPin {
                        Toggle(isOn: Binding(get: { model.settings.lockAdult }, set: { model.setLockAdult($0) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lock adult categories automatically").font(Theme.bodyBold).foregroundColor(.white)
                                Text("Names with Adult, XXX or 18+").font(Theme.small).foregroundColor(Theme.dim)
                            }
                        }
                        .tint(Theme.accent)
                    }
                }

                Panel {
                    Text("Categories").font(Theme.heading).foregroundColor(.white)
                    Text("Tap the eye to hide a category you never use. Hidden categories don't appear in lists or search.")
                        .font(Theme.small).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        ForEach(CategoryKind.allCases) { k in
                            Button(k.label) { kind = k }.buttonStyle(PillButtonStyle(primary: kind == k))
                        }
                    }
                    TextField("Find a category", text: $filter)
                        .textFieldStyle(.plain).font(Theme.body)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: Theme.corner).fill(Theme.panel2))
                        .autocorrectionDisabled()
                    let groups = model.allGroups(kind).filter { filter.isBlank || Fmt.fold($0).contains(Fmt.fold(filter)) }
                    if groups.isEmpty {
                        Text(model.allGroups(kind).isEmpty ? "Open \(kind.label) once to load its categories." : "No matching categories.")
                            .font(Theme.small).foregroundColor(Theme.muted)
                    } else {
                        Button("Show all") { model.showAllCategories(kind) }.buttonStyle(PillButtonStyle())
                        LazyVStack(spacing: 2) {
                            ForEach(groups, id: \.self) { g in row(g) }
                        }
                    }
                }
            }
            .padding(Theme.pad)
        }
        .navigationTitle("Categories & PIN")
        .onAppear {
            model.ensureMovies()
            model.ensureSeries()
        }
        .alert("Remove the PIN?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { model.removePin() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All categories will be unlocked.")
        }
    }

    private func row(_ g: String) -> some View {
        let hidden = model.isHidden(kind, g)
        let locked = model.isLocked(kind, g)
        let auto = model.isLockedAutomatically(g)
        return HStack(spacing: 10) {
            Text(g).font(Theme.body).foregroundColor(hidden ? Theme.dim : .white).lineLimit(1)
            Spacer(minLength: 8)
            if model.hasPin {
                Button { model.setLocked(kind, g, !locked) } label: {
                    Image(systemName: locked ? "lock.fill" : "lock.open")
                        .foregroundColor(locked ? Theme.amber : Theme.dim)
                        .frame(width: 40, height: 40)
                }
                .disabled(auto)
                .accessibilityLabel(locked ? "Unlock \(g)" : "Lock \(g)")
            }
            Button { model.setHidden(kind, g, !hidden) } label: {
                Image(systemName: hidden ? "eye.slash" : "eye")
                    .foregroundColor(hidden ? Theme.dim : Theme.accentBright)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel(hidden ? "Show \(g)" : "Hide \(g)")
        }
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel2.opacity(0.5)))
    }
}

/// Chip at the end of a category bar to unlock or lock again.
struct ParentalChip: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if model.hasPin {
            Button {
                if model.parentalUnlocked { model.lockAgain() } else { model.requestUnlock() }
            } label: {
                Label(model.parentalUnlocked ? "Lock" : "Unlock", systemImage: model.parentalUnlocked ? "lock.open.fill" : "lock.fill")
                    .font(Theme.small.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .foregroundColor(.white)
                    .background(Capsule().fill(Theme.panel2))
                    .overlay(Capsule().stroke(Theme.amber.opacity(0.6), lineWidth: 1))
            }
        }
    }
}
