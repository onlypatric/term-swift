import SwiftUI
import AppKit

/// The SSH credentials manager. It fills the window's detail pane (like a
/// terminal does) and follows the theme: Expressive paper and olive, or system
/// styling on the glass themes. Shows a list of connections, and an editor
/// that slides in over it.
struct SSHManagerView: View {
    let store: TerminalStore
    let theme: AppTheme
    /// A connection to open in the editor straight away, e.g. after a failed login.
    let openingID: SSHCredential.ID?
    /// Called after a connection was started, so the window can show its tab.
    let onConnect: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(SSHCredentialStore.self) private var credentials
    @State private var editor: Editor?
    /// Drives the cards' staggered entrance; reset whenever the list goes away.
    @State private var cardsAppeared = false

    private var palette: ThemePalette { ThemePalette(theme: theme) }

    struct Editor: Identifiable {
        var credential: SSHCredential
        var isNew: Bool
        var id: SSHCredential.ID { credential.id }
    }

    /// Pushing into the editor and popping back are mirror images: the editor
    /// always slides in from, and out to, the trailing side; the list the leading.
    private static let push = Animation.smooth(duration: 0.38)

    var body: some View {
        ZStack {
            if let editor {
                SSHEditorView(
                    draft: editor.credential, isNew: editor.isNew, theme: theme, store: store,
                    onClose: { withAnimation(Self.push) { self.editor = nil } },
                    onConnect: onConnect
                )
                .id(editor.id)
                .transition(.slideFade(x: 56))
            } else {
                list
                    .transition(.slideFade(x: -56))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The Expressive look is dark whatever the system appearance.
        .environment(\.colorScheme, .dark)
        .onAppear {
            if let openingID, let credential = credentials.credentials.first(where: { $0.id == openingID }) {
                editor = Editor(credential: credential, isNew: false)
            }
        }
    }

    // MARK: List

    private var list: some View {
        VStack(spacing: 0) {
            PaneHeader(title: "SSH Connections", palette: palette, columnWidth: 640)

            if credentials.credentials.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        sectionRow
                        ForEach(Array(credentials.credentials.enumerated()), id: \.element.id) { index, credential in
                            ConnectionCard(
                                credential: credential, palette: palette,
                                onConnect: { connect(credential) },
                                onEdit: { open(credential) }
                            )
                            .opacity(cardsAppeared ? 1 : 0)
                            .offset(y: cardsAppeared ? 0 : 14)
                            // Cards settle in one after another.
                            .animation(.smooth(duration: 0.45).delay(Double(min(index, 8)) * 0.05), value: cardsAppeared)
                        }
                    }
                    .animation(.smooth, value: credentials.credentials)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(60))
            cardsAppeared = true
        }
    }

    /// "3 saved" on the left, the add button on the right, lined up with the cards.
    private var sectionRow: some View {
        HStack {
            Text("\(credentials.credentials.count) saved")
                .font(palette.mono(11).weight(.semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(palette.secondary)
            Spacer()
            Button(action: openNew) {
                Label("New Connection", systemImage: "plus")
            }
            .primaryButton()
        }
        .padding(.bottom, 2)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(palette.surface)
                Circle()
                    .strokeBorder(palette.rule, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .padding(8)
                Image(systemName: "network")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(palette.secondary)
            }
            .frame(width: 64, height: 64)
            .accessibilityHidden(true)

            Text("No connections yet")
                .font(palette.title(20))
                .foregroundStyle(palette.primary)
            Text("Save a host once, then log in with Touch ID instead of typing the password.")
                .foregroundStyle(palette.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            Button("Add a Connection", action: openNew)
                .primaryButton()
                .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: 440)
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.rule, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    // MARK: Actions

    private func openNew() {
        cardsAppeared = false
        withAnimation(Self.push) { editor = Editor(credential: SSHCredential(), isNew: true) }
    }

    private func open(_ credential: SSHCredential) {
        cardsAppeared = false
        withAnimation(Self.push) { editor = Editor(credential: credential, isNew: false) }
    }

    private func connect(_ credential: SSHCredential) {
        store.connect(to: credential, settings: settings)
        onConnect()
    }
}

// MARK: - Card

/// One saved connection. The Connect pill is the main action and fills in on
/// hover; clicking elsewhere on the card opens the editor.
private struct ConnectionCard: View {
    let credential: SSHCredential
    let palette: ThemePalette
    let onConnect: () -> Void
    let onEdit: () -> Void

    @State private var isHovering = false

    /// The name, or the host when unnamed (the line below already shows user@host).
    private var title: String { credential.name.isEmpty ? credential.host : credential.name }

    private var initial: String {
        String((title.first ?? "·").uppercased())
    }

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(palette.field)
                Circle().strokeBorder(palette.accent.opacity(isHovering ? 0.8 : 0.35), lineWidth: 1)
                if title.first?.isLetter == true {
                    Text(initial)
                        .font(palette.title(20))
                        .foregroundStyle(palette.accent)
                } else {
                    // IP addresses and the like have no meaningful first letter.
                    Image(systemName: "server.rack")
                        .font(.system(size: 17, weight: .light))
                        .foregroundStyle(palette.accent)
                }
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: title)
                    .font(palette.title(17))
                    .foregroundStyle(palette.primary)
                    .lineLimit(1)
                Text(verbatim: credential.destination + (credential.port == 22 ? "" : ":\(credential.port)"))
                    .font(palette.mono(12))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if credential.hasPassword || !credential.identityFile.isEmpty {
                    HStack(spacing: 6) {
                        if credential.hasPassword { chip("lock.fill", "Password") }
                        if !credential.identityFile.isEmpty { chip("key.fill", "Key") }
                    }
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 8)

            Button("Edit", action: onEdit)
                .buttonStyle(.plain)
                .foregroundStyle(palette.secondary)
                .opacity(isHovering ? 1 : 0)
            Button("Connect", action: onConnect)
                .buttonStyle(ConnectPillStyle(palette: palette, isHighlighted: isHovering))
                .disabled(!credential.isValid)
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isHovering ? palette.accent.opacity(0.55) : palette.rule, lineWidth: 1)
        }
        // A slight lift on hover.
        .shadow(color: .black.opacity(isHovering ? 0.28 : 0), radius: 12, y: 5)
        .offset(y: isHovering ? -1 : 0)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.18)) { isHovering = hovering }
        }
        .onTapGesture(perform: onEdit)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Connect", onConnect)
        .accessibilityAction(named: "Edit", onEdit)
    }

    private func chip(_ symbol: String, _ label: LocalizedStringKey) -> some View {
        Label(label, systemImage: symbol)
            .font(.caption2.weight(.medium))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(palette.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(palette.field, in: Capsule())
    }
}

/// Outlined until the card is hovered, then filled olive with an arrow.
private struct ConnectPillStyle: ButtonStyle {
    let palette: ThemePalette
    let isHighlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.label
            Image(systemName: "arrow.right")
                .font(.caption.weight(.bold))
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(isHighlighted ? ExpressiveStyle.paper : palette.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Capsule().fill(isHighlighted ? palette.accent : .clear))
        .overlay {
            Capsule().strokeBorder(
                isHighlighted ? Color.white.opacity(0.18) : palette.primary.opacity(0.3), lineWidth: 1)
        }
        .scaleEffect(configuration.isPressed ? 0.96 : 1)
        .contentShape(Capsule())
    }
}

// MARK: - Push transition

/// Slides sideways while fading: the same modifier plays forwards when a view
/// enters and backwards when it leaves, so push and pop mirror each other.
private struct SlideFade: ViewModifier {
    let x: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.offset(x: x).opacity(opacity)
    }
}

private extension AnyTransition {
    static func slideFade(x: CGFloat) -> AnyTransition {
        .modifier(active: SlideFade(x: x, opacity: 0), identity: SlideFade(x: 0, opacity: 1))
    }
}

// MARK: - Editor

/// Edits one connection in place. The saved password is never shown until the
/// user passes Touch ID / their Mac password, inline, and it hides again after
/// a short countdown.
private struct SSHEditorView: View {
    @State private var draft: SSHCredential
    /// The connection as it was when the editor opened, to tell if anything changed.
    private let original: SSHCredential
    let isNew: Bool
    let theme: AppTheme
    let store: TerminalStore
    let onClose: () -> Void
    let onConnect: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(SSHCredentialStore.self) private var credentials

    enum PasswordEdit { case unchanged, set, remove }
    enum Reveal { case hidden, authenticating, shown(String) }

    @State private var passwordEdit = PasswordEdit.unchanged
    @State private var newPassword = ""
    @State private var reveal = Reveal.hidden
    @State private var countdownRunning = false
    @State private var confirmingDelete = false
    @State private var errorMessage: String?

    /// How long a revealed password stays on screen.
    private let revealSeconds = 15.0

    init(draft: SSHCredential, isNew: Bool, theme: AppTheme, store: TerminalStore,
         onClose: @escaping () -> Void, onConnect: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        original = draft
        self.isNew = isNew
        self.theme = theme
        self.store = store
        self.onClose = onClose
        self.onConnect = onConnect
    }

    private var palette: ThemePalette { ThemePalette(theme: theme) }

    // MARK: Validation

    /// The draft with stray whitespace removed.
    private var cleaned: SSHCredential {
        var credential = draft
        credential.name = credential.name.trimmingCharacters(in: .whitespacesAndNewlines)
        credential.host = credential.host.trimmingCharacters(in: .whitespacesAndNewlines)
        credential.user = credential.user.trimmingCharacters(in: .whitespacesAndNewlines)
        credential.identityFile = credential.identityFile.trimmingCharacters(in: .whitespacesAndNewlines)
        return credential
    }

    private var issue: String? {
        let credential = cleaned
        func bad(_ value: String) -> Bool {
            value.hasPrefix("-") || value.rangeOfCharacter(from: .whitespacesAndNewlines) != nil
        }
        if bad(credential.host) { return String(localized: "The host can't start with “-” or contain spaces.") }
        if bad(credential.user) { return String(localized: "The user can't start with “-” or contain spaces.") }
        if !(1...65535).contains(credential.port) { return String(localized: "The port must be between 1 and 65535.") }
        return nil
    }

    private var canSave: Bool { !cleaned.host.isEmpty && issue == nil }

    /// Whether leaving now would throw something away.
    private var isDirty: Bool { cleaned != original || passwordEdit != .unchanged }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(
                title: isNew ? "New Connection" : "Edit Connection",
                subtitle: cleaned.destination.isEmpty ? String(localized: "Where do you want to log in?") : cleaned.destination,
                palette: palette
            ) {
                // Going back is also the way to abandon edits, so it says so.
                Button(action: onClose) {
                    Label {
                        if isDirty { Text("Discard Changes") } else { Text("Connections") }
                    } icon: {
                        Image(systemName: isDirty ? "xmark" : "chevron.left")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .foregroundStyle(isDirty ? palette.danger : palette.secondary)
                }
                .buttonStyle(.plain)
                .animation(.snappy, value: isDirty)
            } trailing: {
                EmptyView()
            }

            ScrollView {
                VStack(spacing: 16) {
                    card("Where", symbol: "network") { whereFields }
                    card("Logging in", symbol: "key") { loginFields }
                    card("Password", symbol: "lock") { passwordContent }

                    if let message = errorMessage ?? issue {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(palette.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity)
                    }

                    footer
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .animation(.smooth, value: passwordEdit)
        .animation(.smooth, value: confirmingDelete)
        .animation(.smooth, value: issue)
    }

    // MARK: Sections

    private func card<Content: View>(_ title: LocalizedStringKey, symbol: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        PaneCard(title, symbol: symbol, palette: palette, content: content)
    }

    private func field<Content: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(palette.secondary)
            fieldBox(content)
        }
    }

    private func fieldBox<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .textFieldStyle(.plain)
            .font(palette.mono(14))
            .foregroundStyle(palette.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(palette.rule, lineWidth: 1)
            }
    }

    private var whereFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("Name (optional)") {
                TextField("", text: $draft.name, prompt: Text("Build server"))
            }
            HStack(alignment: .top, spacing: 12) {
                field("Host") {
                    TextField("", text: $draft.host, prompt: Text("example.com"))
                        .autocorrectionDisabled()
                }
                field("Port") {
                    TextField("", value: $draft.port, format: .number.grouping(.never), prompt: Text("22"))
                }
                .frame(width: 90)
            }
            field("User (optional)") {
                TextField("", text: $draft.user, prompt: Text("patric"))
                    .autocorrectionDisabled()
            }
        }
    }

    private var loginFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            field("Key file (optional)") {
                HStack {
                    TextField("", text: $draft.identityFile, prompt: Text("~/.ssh/id_ed25519"))
                        .autocorrectionDisabled()
                    Button("Choose…", action: chooseKeyFile)
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.accent)
                }
            }
            Text("Leave it empty to use your default keys.")
                .font(.caption)
                .foregroundStyle(palette.secondary)
        }
    }

    // MARK: Password

    @ViewBuilder
    private var passwordContent: some View {
        switch passwordEdit {
        case .set:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    fieldBox { SecureField("", text: $newPassword, prompt: Text("Password")) }
                    if draft.hasPassword {
                        Button("Cancel") {
                            passwordEdit = .unchanged
                            newPassword = ""
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.secondary)
                    }
                }
                keychainNote
            }
        case .remove:
            HStack {
                Label("The saved password will be removed when you save.", systemImage: "trash")
                    .foregroundStyle(palette.secondary)
                Spacer()
                Button("Undo") { passwordEdit = .unchanged }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
            }
        case .unchanged:
            if draft.hasPassword {
                savedPassword
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("No password saved. Keys work, or type it in the terminal.")
                            .foregroundStyle(palette.secondary)
                        Spacer()
                        Button("Add Password") { passwordEdit = .set }
                            .buttonStyle(QuietButtonStyle(palette: palette))
                    }
                    keychainNote
                }
            }
        }
    }

    private var keychainNote: some View {
        Text("Stored in your Keychain. Using or showing it needs Touch ID or your Mac password.")
            .font(.caption)
            .foregroundStyle(palette.secondary)
    }

    @ViewBuilder
    private var savedPassword: some View {
        switch reveal {
        case .hidden:
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(palette.accent)
                Text(verbatim: "••••••••••")
                    .font(palette.mono(14))
                    .foregroundStyle(palette.primary)
                Spacer()
                Button("Reveal") { withAnimation(.smooth) { reveal = .authenticating } }
                    .buttonStyle(QuietButtonStyle(palette: palette))
                Button("Change") { passwordEdit = .set }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.secondary)
                Button("Remove") { passwordEdit = .remove }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.danger)
            }

        case .authenticating:
            InlineTouchID(
                reason: LocalizedStringResource("show the saved password for \(draft.displayName)"),
                caption: "Touch the sensor to show the password",
                palette: palette,
                onSuccess: revealPassword,
                onCancel: { withAnimation(.smooth) { reveal = .hidden } }
            )
            .transition(.opacity)

        case .shown(let password):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(verbatim: password)
                        .font(palette.mono(14))
                        .foregroundStyle(palette.primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Hide", action: hidePassword)
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.secondary)
                }
                // Drains over the time the password stays visible.
                Capsule()
                    .fill(palette.accent.opacity(0.6))
                    .frame(height: 2)
                    .scaleEffect(x: countdownRunning ? 0 : 1, anchor: .leading)
                    .onAppear {
                        withAnimation(.linear(duration: revealSeconds)) { countdownRunning = true }
                    }
                Text("It hides itself in a few seconds.")
                    .font(.caption)
                    .foregroundStyle(palette.secondary)
            }
            .task {
                do { try await Task.sleep(for: .seconds(revealSeconds)) } catch { return }
                hidePassword()
            }
            .transition(.opacity)
        }
    }

    private func revealPassword() {
        guard let password = credentials.storedPassword(for: draft) else {
            errorMessage = String(localized: "The password is no longer in your Keychain.")
            reveal = .hidden
            return
        }
        countdownRunning = false
        withAnimation(.smooth) { reveal = .shown(password) }
    }

    private func hidePassword() {
        countdownRunning = false
        withAnimation(.smooth) { reveal = .hidden }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if !isNew {
                if confirmingDelete {
                    Text("Delete “\(draft.displayName)”?")
                        .foregroundStyle(palette.danger)
                    Button("Delete") { delete() }
                        .buttonStyle(QuietButtonStyle(palette: palette, isDestructive: true))
                    Button("Keep") { confirmingDelete = false }
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.secondary)
                } else {
                    Button("Delete Connection") { confirmingDelete = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.danger)
                }
            }
            Spacer()
            Button("Save") {
                if save() != nil { onClose() }
            }
            .buttonStyle(QuietButtonStyle(palette: palette))
            .opacity(canSave ? 1 : 0.4)
            .disabled(!canSave)

            Button("Save & Connect") {
                if let saved = save() {
                    store.connect(to: saved, settings: settings)
                    onConnect()
                }
            }
            .primaryButton()
            .opacity(canSave ? 1 : 0.4)
            .disabled(!canSave)
        }
        .padding(.top, 4)
    }

    // MARK: Actions

    /// Saves to the store (and Keychain). Returns the saved connection.
    private func save() -> SSHCredential? {
        errorMessage = nil
        let credential = cleaned
        let password: String? = switch passwordEdit {
        case .unchanged: nil
        case .set: newPassword.isEmpty ? nil : newPassword
        case .remove: ""
        }
        guard credentials.save(credential, password: password) else {
            errorMessage = String(localized: "Couldn't save the password to the Keychain.")
            return nil
        }
        return credentials.credentials.first { $0.id == credential.id }
    }

    private func delete() {
        credentials.delete(draft)
        onClose()
    }

    private func chooseKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // Keys live in a hidden folder.
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory()).appending(path: ".ssh")
        panel.message = String(localized: "Choose a private key")
        if panel.runModal() == .OK, let url = panel.url {
            draft.identityFile = (url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
        }
    }
}

// MARK: - Sidebar pieces

/// Sidebar toolbar menu: connect to a saved host in one click, or open the manager.
struct SSHMenu: View {
    let store: TerminalStore
    let onManage: () -> Void
    let onConnect: () -> Void
    @Environment(AppSettings.self) private var settings
    @Environment(SSHCredentialStore.self) private var credentials

    var body: some View {
        Menu {
            ForEach(credentials.credentials.filter(\.isValid)) { credential in
                Button(credential.displayName) {
                    store.connect(to: credential, settings: settings)
                    onConnect()
                }
            }
            if !credentials.credentials.isEmpty { Divider() }
            Button("Manage Connections…", action: onManage)
        } label: {
            Label("SSH", systemImage: "network")
        }
        .help("SSH Connections")
    }
}

#Preview("Manager") {
    var build = SSHCredential()
    build.name = "Build server"
    build.host = "build.example.com"
    build.user = "patric"
    build.hasPassword = true
    var nas = SSHCredential()
    nas.host = "192.168.1.20"
    nas.port = 2222
    nas.user = "admin"
    nas.identityFile = "~/.ssh/id_ed25519"

    return SSHManagerView(store: TerminalStore(), theme: .expressive, openingID: nil, onConnect: {})
        .environment(AppSettings(defaults: UserDefaults(suiteName: "ShellSwiftPreview") ?? .standard))
        .environment(SSHCredentialStore(previewing: [build, nas]))
        .frame(width: 760, height: 560)
        .background(ExpressiveStyle.paper)
}

#Preview("Editor") {
    var build = SSHCredential()
    build.name = "Build server"
    build.host = "build.example.com"
    build.user = "patric"
    build.hasPassword = true

    return SSHManagerView(store: TerminalStore(), theme: .expressive, openingID: build.id, onConnect: {})
        .environment(AppSettings(defaults: UserDefaults(suiteName: "ShellSwiftPreview") ?? .standard))
        .environment(SSHCredentialStore(previewing: [build]))
        .frame(width: 760, height: 760)
        .background(ExpressiveStyle.paper)
}

#Preview("Manager, empty") {
    SSHManagerView(store: TerminalStore(), theme: .expressive, openingID: nil, onConnect: {})
        .environment(AppSettings(defaults: UserDefaults(suiteName: "ShellSwiftPreview") ?? .standard))
        .environment(SSHCredentialStore(previewing: []))
        .frame(width: 760, height: 520)
        .background(ExpressiveStyle.paper)
}
