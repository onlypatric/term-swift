import SwiftUI
import LocalAuthentication

struct ContentView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.appearsActive) private var appearsActive
    @State private var store = TerminalStore()

    private var isExpressive: Bool { settings.theme == .expressive }

    var body: some View {
        NavigationSplitView {
            // The sidebar always uses the Expressive look, whatever the theme.
            TerminalSidebar(store: store)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 340)
        } detail: {
            detail
        }
        .background {
            // Expressive paints warm paper; the glass themes use the window-level
            // glass installed by `GlassWindowConfigurator`.
            if isExpressive {
                ExpressiveStyle.paper.ignoresSafeArea()
            }
        }
        .tint(isExpressive ? ExpressiveStyle.olive : nil)
        .frame(minWidth: 640, minHeight: 360)
        // Remove the default opaque window background so the glass shows.
        .containerBackground(.clear, for: .window)
        .background(GlassWindowConfigurator(theme: settings.theme))
        .focusedSceneValue(\.terminalStore, store)
        .onAppear {
            if store.sessions.isEmpty { store.newSession(settings: settings) }
        }
        // Leaving the window locks the visible terminal if it ran sudo, so
        // coming back asks for Touch ID. Locking happens on the way out (not on
        // return) so the Touch ID panel itself can't cause a relock loop.
        .onChange(of: appearsActive) { _, active in
            if !active { store.selectedSession?.lockIfPrivileged() }
        }
        // End the window's shells when it closes.
        .onDisappear { store.closeAll() }
        // Push text color changes to terminals that aren't currently visible too.
        .onChange(of: settings.foregroundColor) { store.apply(settings) }
    }

    @ViewBuilder
    private var detail: some View {
        if let session = store.selectedSession {
            VStack(spacing: 0) {
                TitleBarView(session: session, theme: settings.theme)
                if session.isLocked {
                    // The terminal view isn't hosted at all while locked, so it
                    // can't be seen or receive keystrokes.
                    LockedTerminalView(session: session, theme: settings.theme)
                        .id(session.id)
                } else {
                    ShellTerminalView(session: session, foreground: settings.nsForegroundColor)
                        // A new host per session, so switching re-parents the right terminal.
                        .id(session.id)
                        .padding([.horizontal, .bottom], 12)
                }
            }
            // Our own title bar replaces the system one, so extend under it.
            .ignoresSafeArea(.container, edges: .top)
        } else if isExpressive {
            ExpressiveEmptyState { store.newSession(settings: settings) }
        } else {
            ContentUnavailableView {
                Label("No Terminals", systemImage: "apple.terminal")
            } description: {
                Text("Open a new terminal to get started.")
            } actions: {
                Button("New Terminal") { store.newSession(settings: settings) }
            }
        }
    }
}

// MARK: - Sidebar

/// Lists the window's terminals, in the Expressive look. Every terminal keeps
/// running while another one is selected.
private struct TerminalSidebar: View {
    @Bindable var store: TerminalStore
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Terminals")
                .font(ExpressiveStyle.titleFont(size: 26))
                .foregroundStyle(ExpressiveStyle.cream)
                .squiggleUnderline()
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 24)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(store.sessions) { session in
                        row(for: session)
                    }
                    .reorderable()
                }
                // Drag rows up and down to sort the terminals.
                .reorderContainer(for: TerminalSession.self) { difference in
                    withAnimation(.snappy) { store.reorder(difference) }
                }
                .padding(.horizontal, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ExpressiveStyle.paper.ignoresSafeArea())
        // Lives in the sidebar's part of the toolbar, next to the sidebar
        // toggle, so it's only shown while the sidebar is open.
        .toolbar {
            ToolbarItem {
                Button {
                    store.newSession(settings: settings)
                } label: {
                    Label("New Terminal", systemImage: "plus")
                }
                .help("New Terminal (⌘T)")
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func row(for session: TerminalSession) -> some View {
        SessionRow(
            session: session,
            isSelected: store.selectedID == session.id,
            onSelect: { store.selectedID = session.id },
            onClose: { store.close(session) }
        )
        .contextMenu {
            Button("Close Terminal", role: .destructive) { store.close(session) }
        }
    }
}

/// A sidebar row: the directory name in serif, and underneath the command
/// that's running (in olive) or the last one that ran. Hovering shows a red
/// button that ends the terminal.
private struct SessionRow: View {
    let session: TerminalSession
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            StatusDot(session: session, style: .expressive)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.shortName)
                        .font(ExpressiveStyle.titleFont(size: 16))
                        .foregroundStyle(ExpressiveStyle.cream)
                        .lineLimit(1)
                    if session.isLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ExpressiveStyle.olive)
                            .accessibilityLabel("Locked")
                    }
                }
                if session.isLocked {
                    // Don't reveal what a locked terminal is doing.
                    Text("Locked")
                        .font(ExpressiveStyle.monoFont(size: 11))
                        .foregroundStyle(ExpressiveStyle.muted)
                } else if let command = session.recentCommand {
                    Text(command)
                        .font(ExpressiveStyle.monoFont(size: 11))
                        .foregroundStyle(session.runningCommand != nil
                                         ? ExpressiveStyle.olive
                                         : ExpressiveStyle.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
        }
        // The delete button floats over the trailing edge so hovering doesn't
        // reflow the row.
        .overlay(alignment: .trailing) {
            if isHovering {
                Button(action: onClose) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ExpressiveStyle.brick)
                        .frame(width: 24, height: 24)
                        .background(ExpressiveStyle.brick.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Close Terminal")
                .accessibilityLabel("Close Terminal")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(ExpressiveStyle.raised)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(ExpressiveStyle.oliveInk.opacity(0.55), lineWidth: 1)
                    }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .onTapGesture(perform: onSelect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, onSelect)
        .accessibilityAction(named: "Close Terminal", onClose)
    }
}

// MARK: - Status dot

/// The last command's status: success, failure, or nothing run yet. A ring
/// means a command is running right now.
private struct StatusDot: View {
    enum Style { case system, expressive }

    let session: TerminalSession
    let style: Style

    private var fill: Color {
        switch (session.lastExitCode, style) {
        case (nil, .system): .secondary.opacity(0.5)
        case (nil, .expressive): ExpressiveStyle.rule
        case (0?, .system): .green
        case (0?, .expressive): ExpressiveStyle.olive
        case (_, .system): .red
        case (_, .expressive): ExpressiveStyle.brick
        }
    }

    private var ringColor: Color {
        style == .expressive ? ExpressiveStyle.olive : .accentColor
    }

    private var description: String {
        if let command = session.runningCommand, !session.isLocked {
            return String(localized: "Running \(command)")
        }
        switch session.lastExitCode {
        case nil: return String(localized: "No command run yet")
        case 0?: return String(localized: "Last command succeeded")
        case let code?: return String(localized: "Last command failed with status \(code)")
        }
    }

    var body: some View {
        Circle()
            .fill(fill)
            .frame(width: 9, height: 9)
            .overlay {
                if session.runningCommand != nil {
                    Circle()
                        .strokeBorder(ringColor, lineWidth: 1.5)
                        .frame(width: 15, height: 15)
                }
            }
            .frame(width: 15, height: 15)
            .accessibilityElement()
            .accessibilityLabel(description)
    }
}

// MARK: - Title bar

/// A custom title bar: the shell's current directory as the title, and the
/// command that's running underneath. It sits in the full-size content area
/// of the detail column.
private struct TitleBarView: View {
    let session: TerminalSession
    let theme: AppTheme

    var body: some View {
        Group {
            if theme == .expressive {
                expressive
            } else {
                glass
            }
        }
        // Leave room for the traffic lights / sidebar toggle on both sides so the
        // title stays centered.
        .padding(.horizontal, 84)
        .frame(maxWidth: .infinity)
    }

    /// The running command, kept in the layout (invisibly) when idle so the
    /// title bar doesn't jump.
    private func commandLine(font: Font, color: Color) -> some View {
        // Hidden while locked, so the command isn't revealed.
        let command = session.isLocked ? nil : session.runningCommand
        return Text(command ?? " ")
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(command == nil ? 0 : 1)
            .accessibilityHidden(command == nil)
    }

    private var glass: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                StatusDot(session: session, style: .system)
                Text(session.displayPath)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            commandLine(font: .system(size: 11).monospaced(), color: .secondary)
        }
        .padding(.top, 8)
        .frame(height: 52, alignment: .top)
    }

    /// Serif directory with a squiggle underline, the running command in mono
    /// below, and a brick "exit N" tag after a failure.
    private var expressive: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                StatusDot(session: session, style: .expressive)
                Text(session.displayPath)
                    .font(ExpressiveStyle.titleFont(size: 22))
                    .foregroundStyle(ExpressiveStyle.cream)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .squiggleUnderline()
                if let code = session.lastExitCode, code != 0, session.runningCommand == nil {
                    Text("exit \(code)")
                        .font(ExpressiveStyle.monoFont(size: 11).weight(.semibold))
                        .foregroundStyle(ExpressiveStyle.brick)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .overlay {
                            Capsule().strokeBorder(ExpressiveStyle.brick.opacity(0.6),
                                                   style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        }
                }
            }
            commandLine(font: ExpressiveStyle.monoFont(size: 12), color: ExpressiveStyle.muted)
        }
        .padding(.top, 10)
        .frame(height: 84, alignment: .top)
    }
}

// MARK: - Lock

/// Shown in place of a terminal that ran sudo, after the user left it. Touch ID
/// runs inline in the window via `LocalAuthenticationView` (no system alert).
/// "Use Password" falls back to the standard system prompt, e.g. with the lid
/// closed or no Touch ID sensor.
private struct LockedTerminalView: View {
    let session: TerminalSession
    let theme: AppTheme

    /// Bumped to recreate the Touch ID view, which starts a fresh evaluation.
    @State private var attempt = 0
    @State private var failureMessage: String?
    /// Checked when the view appears, since it changes with the lid or a
    /// Magic Keyboard being connected.
    @State private var touchIDAvailable = LockedTerminalView.canUseTouchID()
    @State private var isPulsing = false

    private var isExpressive: Bool { theme == .expressive }
    /// The inline Touch ID control inside a ring with a slow pulse, like a
    /// target for your finger, plus a caption saying what to do. The ring is
    /// always in the Expressive look (olive on warm paper), whatever the theme.
    private var touchIDTarget: some View {
        VStack(spacing: 14) {
            ZStack {
                // Outer pulse: draws the eye without being noisy.
                Circle()
                    .stroke(ExpressiveStyle.olive.opacity(0.35), lineWidth: 2)
                    .scaleEffect(isPulsing ? 1.18 : 1)
                    .opacity(isPulsing ? 0 : 1)
                Circle()
                    .fill(ExpressiveStyle.raised)
                Circle()
                    .strokeBorder(ExpressiveStyle.olive, lineWidth: 1.5)
                Circle()
                    .strokeBorder(ExpressiveStyle.oliveInk.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .padding(7)

                LocalAuthenticationView(
                    reason: Text("unlock a terminal that used administrator privileges")
                ) { result in
                    switch result {
                    case .success:
                        session.unlock()
                    case .failure(let error):
                        failureMessage = message(for: error)
                    }
                } label: {
                    EmptyView()
                }
                // Smaller than the rings, so they frame the fingerprint
                // rather than overlap it.
                .controlSize(.regular)
                .id(attempt)
            }
            .frame(width: 112, height: 112)
            .onAppear {
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                    isPulsing = true
                }
            }

            Text("Touch the sensor to unlock")
                .font(.callout.weight(.medium))
                .foregroundStyle(isExpressive ? ExpressiveStyle.cream : .primary)
        }
    }

    /// Whether Touch ID (or an Apple Watch) can authenticate right now.
    private static func canUseTouchID() -> Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometricsOrCompanion, error: nil)
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("This terminal ran sudo")
                    .font(isExpressive ? ExpressiveStyle.titleFont(size: 20) : .title3.weight(.semibold))
                    .foregroundStyle(isExpressive ? ExpressiveStyle.cream : .primary)
                Text("Unlock to see it again.")
                    .foregroundStyle(isExpressive ? ExpressiveStyle.muted : .secondary)
            }
            .multilineTextAlignment(.center)

            // Only offer Touch ID when the Mac can do it right now (no sensor,
            // lid closed, nothing enrolled…). Otherwise the password button is
            // the only way in.
            if touchIDAvailable {
                touchIDTarget
            }

            if let failureMessage {
                Text(failureMessage)
                    .font(.callout)
                    .foregroundStyle(isExpressive ? ExpressiveStyle.brick : .red)
            }

            HStack(spacing: 10) {
                if touchIDAvailable {
                    if failureMessage != nil {
                        Button("Try Again") {
                            failureMessage = nil
                            attempt += 1
                        }
                    }
                    Button("Use Password…", action: unlockWithPassword)
                } else {
                    // Without Touch ID, the password is the main action.
                    Button("Unlock with Password…", action: unlockWithPassword)
                        .buttonStyle(OliveButtonStyle())
                }
            }
            .buttonStyle(.borderless)
            .tint(isExpressive ? ExpressiveStyle.olive : nil)
        }
        .onAppear { touchIDAvailable = Self.canUseTouchID() }
        .padding(36)
        .frame(maxWidth: 380)
        .overlay {
            if isExpressive {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(ExpressiveStyle.rule, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    /// Falls back to the system prompt, which also accepts the login password.
    private func unlockWithPassword() {
        Task {
            do {
                if try await LAContext().evaluatePolicy(
                    .deviceOwnerAuthentication,
                    localizedReason: String(localized: "unlock a terminal that used administrator privileges")
                ) {
                    session.unlock()
                }
            } catch {
                failureMessage = message(for: error)
            }
        }
    }

    private func message(for error: any Error) -> String? {
        switch (error as? LAError)?.code {
        case .userCancel, .systemCancel, .appCancel: String(localized: "Cancelled.")
        case .biometryNotAvailable, .biometryNotEnrolled: String(localized: "Touch ID isn't available. Use your password instead.")
        case .biometryLockout: String(localized: "Touch ID is locked. Use your password instead.")
        default: String(localized: "Couldn't unlock. Try again.")
        }
    }
}

#Preview("Locked") {
    LockedTerminalView(
        session: TerminalSession(directory: NSHomeDirectory(), foreground: .white),
        theme: .expressive
    )
    .frame(width: 600, height: 420)
    .background(ExpressiveStyle.paper)
    .environment(\.colorScheme, .dark)
}

// MARK: - Empty state

/// "No terminals" in the Expressive look: a dashed card with a serif heading
/// and an olive button.
private struct ExpressiveEmptyState: View {
    let newTerminal: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(ExpressiveStyle.raised)
                Circle()
                    .strokeBorder(ExpressiveStyle.rule, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .padding(8)
                Image(systemName: "apple.terminal")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(ExpressiveStyle.muted)
            }
            .frame(width: 64, height: 64)
            .accessibilityHidden(true)

            Text("Nothing running yet")
                .font(ExpressiveStyle.titleFont(size: 20))
                .foregroundStyle(ExpressiveStyle.cream)
            Text("Open a terminal and it'll keep running here, even in the background.")
                .font(.body)
                .foregroundStyle(ExpressiveStyle.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
            Button("Open a Terminal", action: newTerminal)
                .buttonStyle(OliveButtonStyle())
                .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: 420)
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(ExpressiveStyle.rule, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

// MARK: - Window configuration

/// Makes the hosting `NSWindow` non-opaque with no title bar chrome and installs
/// an `NSGlassEffectView` *behind* the window's content view. Because the glass
/// lives below the SwiftUI/terminal views in the window's view hierarchy, it
/// can't blur or composite over them. The theme picks the glass style, or hides
/// the glass for Expressive.
private struct GlassWindowConfigurator: NSViewRepresentable {
    let theme: AppTheme

    func makeNSView(context: Context) -> ConfiguringView {
        let view = ConfiguringView()
        view.theme = theme
        return view
    }

    func updateNSView(_ nsView: ConfiguringView, context: Context) {
        nsView.theme = theme
    }

    /// Marker subclass so the glass is installed only once per window.
    private final class WindowGlassView: NSGlassEffectView {}

    final class ConfiguringView: NSView {
        var theme: AppTheme = .glassClear {
            didSet { applyTheme() }
        }
        private weak var glass: WindowGlassView?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            installGlass(in: window)
            applyTheme()
        }

        private func installGlass(in window: NSWindow) {
            // The content view's superview is the window's frame view, which
            // spans the full window, including the title bar area.
            guard let contentView = window.contentView,
                  let frameView = contentView.superview
            else { return }
            if let existing = frameView.subviews.first(where: { $0 is WindowGlassView }) as? WindowGlassView {
                glass = existing
                return
            }
            let glass = WindowGlassView(frame: frameView.bounds)
            // The window server already clips to the window's rounded shape.
            glass.cornerRadius = 0
            glass.autoresizingMask = [.width, .height]
            frameView.addSubview(glass, positioned: .below, relativeTo: contentView)
            self.glass = glass
        }

        private func applyTheme() {
            guard let glass else { return }
            // Strength knobs: `.regular` is frostier than `.clear`, and the tint's
            // alpha controls how strongly the glass is pushed toward that color.
            switch theme {
            case .glassClear:
                glass.isHidden = false
                glass.style = .clear
                glass.tintColor = NSColor(white: 0.0, alpha: 0.01)
            case .glassRegular:
                glass.isHidden = false
                glass.style = .regular
                glass.tintColor = NSColor(white: 0.0, alpha: 0.1)
            case .expressive:
                glass.isHidden = true
            }
        }
    }
}

#Preview {
    ContentView()
        .environment(AppSettings())
}

#Preview("Expressive") {
    // Scratch defaults so the preview doesn't change the real settings.
    let settings = AppSettings(defaults: UserDefaults(suiteName: "ShellSwiftPreview") ?? .standard)
    settings.theme = .expressive
    return ContentView()
        .environment(settings)
}
