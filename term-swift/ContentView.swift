import SwiftUI

struct ContentView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.appearsActive) private var appearsActive
    @State private var store = TerminalStore()
    /// A terminal from another window is being dragged over this window.
    @State private var isReceivingMove = false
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
        // The whole window accepts a terminal dragged from another window,
        // so it also works when this one is empty.
        .dropDestination(for: TerminalDrag.self) { items, _ in
            isReceivingMove = false
            for item in items { store.adopt(sessionID: item.id) }
        }
        // Light up only when the dragged terminal comes from another window;
        // dragging inside this one is plain reordering.
        .onDropSessionUpdated { session in
            switch session.phase {
            case .entering, .active:
                let ids = session.localSession?.draggedItemIDs(for: TerminalSession.ID.self) ?? []
                let isForeign = ids.contains { id in !store.sessions.contains { $0.id == id } }
                withAnimation(.snappy(duration: 0.2)) { isReceivingMove = isForeign }
            default:
                withAnimation(.snappy(duration: 0.2)) { isReceivingMove = false }
            }
        }
        .overlay {
            if isReceivingMove {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(ExpressiveStyle.olive.opacity(0.12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(ExpressiveStyle.olive,
                                          style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }
                    .overlay {
                        Label("Move here", systemImage: "arrow.down.to.line")
                            .font(ExpressiveStyle.titleFont(size: 15))
                            .foregroundStyle(ExpressiveStyle.cream)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(ExpressiveStyle.raised, in: Capsule())
                    }
                    .padding(6)
                    .allowsHitTesting(false)
                    .transition(.opacity)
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
            if !active { store.selectedSession?.lockOnLeave() }
        }
        // End the window's shells when it closes.
        .onDisappear { store.closeAll() }
        // Push text color changes to terminals that aren't currently visible too.
        .onChange(of: settings.foregroundColor) { store.apply(settings) }
        // Resize the history of terminals that are already open.
        .onChange(of: settings.scrollbackLines) { store.apply(settings) }
    }

    @ViewBuilder
    private var detail: some View {
        if let pane = store.pane {
            Group {
                switch pane {
                case .connections:
                    SSHManagerView(store: store, theme: settings.theme, openingID: store.managerTarget) {
                        store.pane = nil
                    }
                    .id(store.managerTarget)
                case .settings:
                    SettingsPane(theme: settings.theme)
                }
            }
            // Panes draw their own header under the system title bar.
            .ignoresSafeArea(.container, edges: .top)
        } else if let session = store.selectedSession {
            VStack(spacing: 0) {
                TitleBarView(session: session, theme: settings.theme)
                if session.isLocked {
                    // The terminal view isn't hosted at all while locked, so it
                    // can't be seen or receive keystrokes.
                    LockedTerminalView(session: session, theme: settings.theme)
                        .environment(\.colorScheme, .dark)
                        .id(session.id)
                } else if let ssh = session.ssh, ssh.hidesTerminal {
                    // Logging in over SSH: Touch ID, progress, or what went wrong.
                    SSHStatusView(session: session, connection: ssh, store: store, theme: settings.theme) {
                        store.showConnections(editing: ssh.credential.id)
                    }
                    .environment(\.colorScheme, .dark)
                    .id(session.id)
                } else {
                    ShellTerminalView(session: session, foreground: settings.nsForegroundColor)
                        // A new host per session, so switching re-parents the right terminal.
                        .id(session.id)
                        .padding([.horizontal, .bottom], 12)
                        .transition(.opacity)
                }
            }
            .animation(.smooth(duration: 0.4), value: session.ssh?.phase)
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
                // A plain VStack, not a lazy one: a lazy stack reports every
                // dragged row's ID twice while the reorder placeholder is up.
                VStack(spacing: 4) {
                    ForEach(store.sessions) { session in
                        row(for: session)
                    }
                    .reorderable()
                }
                // Drag rows up and down to sort the terminals.
                .reorderContainer(for: TerminalSession.self) { difference in
                    withAnimation(.snappy) { store.reorder(difference) }
                }
                // Rows can also be dragged into another window's sidebar.
                .dragContainer(for: TerminalDrag.self) { ids in
                    ids.map { TerminalDrag(id: $0) }
                }
                .padding(.horizontal, 10)
            }

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ExpressiveStyle.paper.ignoresSafeArea())
        // Lives in the sidebar's part of the toolbar, next to the sidebar
        // toggle, so it's only shown while the sidebar is open.
        .toolbar {
            ToolbarItem {
                SSHMenu(store: store, onManage: { store.showConnections() }, onConnect: { store.pane = nil })
            }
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

    /// Pinned under the terminal list: buttons that open window panes.
    private var footer: some View {
        VStack(spacing: 2) {
            paneButton("SSH Connections", symbol: "network", pane: .connections) { store.showConnections() }
            paneButton("Settings", symbol: "gearshape", pane: .settings) {
                withAnimation(.smooth) { store.pane = .settings }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .overlay(alignment: .top) {
            Rectangle().fill(ExpressiveStyle.rule).frame(height: 1).padding(.horizontal, 18)
        }
    }

    private func paneButton(_ title: LocalizedStringKey, symbol: String, pane: TerminalStore.Pane,
                            action: @escaping () -> Void) -> some View {
        let isSelected = store.pane == pane
        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ExpressiveStyle.olive)
                    .frame(width: 15)
                Text(title)
                    .font(ExpressiveStyle.titleFont(size: 14))
                    .foregroundStyle(ExpressiveStyle.cream)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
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
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func row(for session: TerminalSession) -> some View {
        SessionRow(
            session: session,
            isSelected: store.pane == nil && store.selectedID == session.id,
            onSelect: {
                // Also covers clicking the already selected terminal while
                // a pane is open.
                store.pane = nil
                store.selectedID = session.id
            },
            onClose: { store.close(session) }
        )
        .draggable(containerItemID: session.id)
        .contextMenu {
            if session.ssh == nil && !session.hasUsedPrivilege {
                Button(session.isLockArmed ? "Stop Locking When I Leave" : "Lock When I Leave") {
                    session.toggleLockArmed()
                }
            }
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

    private func sshStatus(for ssh: SSHConnection) -> String {
        switch ssh.phase {
        case .authenticating: String(localized: "Waiting for Touch ID…")
        case .connecting: String(localized: "Connecting…")
        case .failed: String(localized: "Couldn't connect")
        case .connected: ssh.credential.destination
        }
    }

    /// Switches "lock when I leave" for this terminal. Terminals that ran sudo
    /// lock regardless, so for them it's shown on and can't be turned off.
    private var lockButton: some View {
        let enforced = session.hasUsedPrivilege
        let isOn = session.isLockArmed || enforced
        let help: LocalizedStringKey = if enforced {
            "Locks when you leave: this terminal ran sudo"
        } else if isOn {
            "Stop locking when you leave"
        } else {
            "Lock when you leave (Touch ID to come back)"
        }
        return Button {
            withAnimation(.snappy) { session.toggleLockArmed() }
        } label: {
            Image(systemName: isOn ? "lock.fill" : "lock.open")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ExpressiveStyle.olive)
                .frame(width: 24, height: 24)
                .background(ExpressiveStyle.olive.opacity(isOn ? 0.24 : 0.12), in: Circle())
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .disabled(enforced)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityValue(isOn ? Text("On") : Text("Off"))
    }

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
                    if session.isLocked || session.locksWhenLeft {
                        // Solid while locked; an outline means it locks when you leave.
                        Image(systemName: session.isLocked ? "lock.fill" : "lock")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(session.isLocked ? ExpressiveStyle.olive : ExpressiveStyle.muted)
                            .accessibilityLabel(session.isLocked ? Text("Locked") : Text("Locks when you leave"))
                    }
                }
                if session.isLocked {
                    // Don't reveal what a locked terminal is doing.
                    Text("Locked")
                        .font(ExpressiveStyle.monoFont(size: 11))
                        .foregroundStyle(ExpressiveStyle.muted)
                } else if let ssh = session.ssh, ssh.phase != .connected {
                    // An SSH tab that's still logging in, or couldn't.
                    Text(sshStatus(for: ssh))
                        .font(ExpressiveStyle.monoFont(size: 11))
                        .foregroundStyle(ssh.isFailed ? ExpressiveStyle.brick : ExpressiveStyle.olive)
                        .lineLimit(1)
                } else if let command = session.recentCommand {
                    Text(command)
                        .font(ExpressiveStyle.monoFont(size: 11))
                        .foregroundStyle(session.runningCommand != nil
                                         ? ExpressiveStyle.olive
                                         : ExpressiveStyle.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else if let ssh = session.ssh {
                    Text(ssh.credential.destination)
                        .font(ExpressiveStyle.monoFont(size: 11))
                        .foregroundStyle(ExpressiveStyle.muted)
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
                HStack(spacing: 6) {
                    // SSH tabs always lock, so only local terminals get the switch.
                    if session.ssh == nil { lockButton }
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
                }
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
        // A login that failed reads as a failure, like a failed command.
        if session.ssh?.isFailed == true { return style == .expressive ? ExpressiveStyle.brick : .red }
        return switch (session.lastExitCode, style) {
        case (nil, .system): .secondary.opacity(0.5)
        case (nil, .expressive): ExpressiveStyle.rule
        case (0?, .system): .green
        case (0?, .expressive): ExpressiveStyle.olive
        case (_, .system): .red
        case (_, .expressive): ExpressiveStyle.brick
        }
    }

    /// A ring means something is running: a command, or a login in progress.
    private var isBusy: Bool {
        session.runningCommand != nil || session.ssh?.isWorking == true
    }

    private var ringColor: Color {
        style == .expressive ? ExpressiveStyle.olive : .accentColor
    }

    private var description: String {
        if let ssh = session.ssh {
            if ssh.isFailed { return String(localized: "Couldn't connect") }
            if ssh.isWorking { return String(localized: "Connecting") }
        }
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
                if isBusy {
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
        // For an SSH tab with nothing running, show where it's connected to.
        let command = session.isLocked ? nil : (session.runningCommand ?? session.ssh?.credential.destination)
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
/// runs inline in the window (no system alert); "Use Password…" falls back to
/// the standard system prompt. The same panel is used to log in over SSH.
private struct LockedTerminalView: View {
    let session: TerminalSession
    let theme: AppTheme

    var body: some View {
        if session.hasUsedPrivilege {
            panel(title: "This terminal ran sudo",
                  reason: "unlock a terminal that used administrator privileges")
        } else if session.ssh != nil {
            panel(title: "This SSH session is locked", reason: "unlock an SSH session")
        } else {
            panel(title: "This terminal is locked", reason: "unlock a locked terminal")
        }
    }

    private func panel(title: LocalizedStringKey, reason: LocalizedStringResource) -> some View {
        AuthenticationPanel(
            title: title,
            subtitle: "Unlock to see it again.",
            caption: "Touch the sensor to unlock",
            reason: reason,
            theme: theme,
            onSuccess: { session.unlock() }
        )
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
        .environment(SSHCredentialStore(previewing: []))
}

#Preview("Expressive") {
    // Scratch defaults so the preview doesn't change the real settings.
    let settings = AppSettings(defaults: UserDefaults(suiteName: "ShellSwiftPreview") ?? .standard)
    settings.theme = .expressive
    return ContentView()
        .environment(settings)
        .environment(SSHCredentialStore(previewing: []))
}
