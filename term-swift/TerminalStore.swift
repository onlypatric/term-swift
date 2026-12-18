import SwiftUI
import Observation
import SwiftTerm
import UniformTypeIdentifiers

/// The terminals in one window and which one is selected.
@Observable
final class TerminalStore {
    private(set) var sessions: [TerminalSession] = []

    /// What the window's detail pane shows instead of the selected terminal.
    enum Pane { case connections, settings }

    var pane: Pane? {
        didSet {
            // Leaving a sudo terminal for a pane locks it, like switching tabs.
            if pane != nil, oldValue == nil { selectedSession?.lockOnLeave() }
        }
    }

    /// A connection the SSH pane should open in its editor (from a failed login).
    var managerTarget: SSHCredential.ID?

    /// Shows the SSH connections pane, optionally straight in a connection's editor.
    func showConnections(editing id: SSHCredential.ID? = nil) {
        managerTarget = id
        withAnimation(.smooth) { pane = .connections }
    }

    var selectedID: TerminalSession.ID? {
        didSet {
            // Picking or opening any terminal leaves the pane.
            if oldValue != selectedID { pane = nil }
            // Leaving a terminal that ran sudo locks it, so coming back to it
            // (e.g. clicking it in the sidebar) asks for Touch ID.
            guard oldValue != selectedID, let oldValue,
                  let previous = sessions.first(where: { $0.id == oldValue })
            else { return }
            previous.lockOnLeave()
        }
    }

    var selectedSession: TerminalSession? {
        sessions.first { $0.id == selectedID }
    }

    /// Opens a tab for a saved SSH connection and selects it. With a saved
    /// password the tab first asks for Touch ID / the Mac password, inline,
    /// then logs in with it (see `SSHStatusView`). Without one, ssh starts
    /// right away and can ask on the terminal itself.
    @discardableResult
    func connect(to credential: SSHCredential, settings: AppSettings, at index: Int? = nil) -> TerminalSession? {
        guard credential.isValid else { return nil }
        let session = makeSession(settings: settings, ssh: SSHConnection(credential: credential))
        register(session, at: index)
        if !credential.hasPassword { session.beginSSH(password: nil) }
        return session
    }

    /// Replaces a failed SSH tab with a fresh attempt in the same spot.
    func reconnect(_ session: TerminalSession, using credentials: SSHCredentialStore, settings: AppSettings) {
        guard let old = session.ssh?.credential else { return }
        // Use the saved version, which may have been edited since.
        let latest = credentials.credentials.first { $0.id == old.id } ?? old
        let index = sessions.firstIndex { $0.id == session.id }
        // Add the new tab before removing the old one, so closing the old
        // one doesn't select (and so lock) a neighbor.
        connect(to: latest, settings: settings, at: index.map { $0 + 1 })
        close(session)
    }

    /// Opens a new terminal using the current settings and selects it.
    @discardableResult
    func newSession(settings: AppSettings) -> TerminalSession {
        let session = makeSession(settings: settings, ssh: nil)
        register(session, at: nil)
        return session
    }

    private func makeSession(settings: AppSettings, ssh: SSHConnection?) -> TerminalSession {
        TerminalSession(
            directory: settings.resolvedDefaultDirectory,
            foreground: settings.nsForegroundColor,
            scrollback: settings.scrollbackLines,
            ssh: ssh
        )
    }

    private func register(_ session: TerminalSession, at index: Int?) {
        // Remove the terminal from the sidebar when its shell exits.
        session.onExit = { [weak self, weak session] in
            guard let self, let session else { return }
            self.remove(session)
        }
        if let index, sessions.indices.contains(index) || index == sessions.endIndex {
            sessions.insert(session, at: index)
        } else {
            sessions.append(session)
        }
        selectedID = session.id
    }

    /// Ends a terminal's shell and removes it.
    func close(_ session: TerminalSession) {
        session.onExit = nil
        session.terminate()
        remove(session)
    }

    /// Ends every shell, e.g. when the window closes.
    func closeAll() {
        for session in sessions { close(session) }
    }

    /// Applies a drag-to-reorder from the sidebar.
    func reorder(_ difference: ReorderDifference<TerminalSession.ID, ReorderableSingleCollectionIdentifier>) {
        let moving = Set(difference.sources)
        guard !moving.isEmpty else { return }

        // Pull the moved terminals out (keeping their order), then reinsert them.
        var moved: [TerminalSession] = []
        sessions.removeAll { session in
            guard moving.contains(session.id) else { return false }
            moved.append(session)
            return true
        }
        switch difference.destination.position {
        case .before(let id):
            let index = sessions.firstIndex { $0.id == id } ?? sessions.endIndex
            sessions.insert(contentsOf: moved, at: index)
        case .end:
            sessions.append(contentsOf: moved)
        }
    }

    // MARK: Moving between windows

    /// Every window's store, so a drop can find the window a terminal came from.
    private static var liveStores: [WeakStore] = []

    private struct WeakStore { weak var store: TerminalStore? }

    init() {
        Self.liveStores.removeAll { $0.store == nil }
        Self.liveStores.append(WeakStore(store: self))
    }

    /// Moves a running terminal from whichever window holds it into this one,
    /// keeping its shell alive. Returns false if it isn't in another window.
    @discardableResult
    func adopt(sessionID: TerminalSession.ID) -> Bool {
        guard !sessions.contains(where: { $0.id == sessionID }),
              let source = Self.liveStores.lazy.compactMap(\.store).first(where: { store in
                  store.sessions.contains { $0.id == sessionID }
              }),
              let session = source.sessions.first(where: { $0.id == sessionID })
        else { return false }
        source.detach(session)
        register(session, at: nil)
        return true
    }

    /// Takes a terminal out of this window without ending its shell.
    private func detach(_ session: TerminalSession) {
        session.onExit = nil
        remove(session)
    }

    /// Applies settings that affect running terminals.
    func apply(_ settings: AppSettings) {
        let color = settings.nsForegroundColor
        let scrollback = settings.scrollbackLines > 0 ? settings.scrollbackLines : nil
        for session in sessions {
            session.terminalView.nativeForegroundColor = color
            session.terminalView.changeScrollback(scrollback)
        }
    }

    private func remove(_ session: TerminalSession) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions.remove(at: index)
        // If the selected terminal went away, select its neighbor.
        if selectedID == session.id {
            selectedID = sessions.indices.contains(index)
                ? sessions[index].id
                : sessions.last?.id
        }
    }
}

/// What a dragged sidebar row carries: just which terminal it is. The live
/// session is looked up in the app's windows when it's dropped.
struct TerminalDrag: Transferable, Identifiable, Codable {
    let id: TerminalSession.ID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .shellSwiftTerminal)
    }
}

extension UTType {
    static let shellSwiftTerminal = UTType(exportedAs: "com.shellswift.terminal-session")
}

extension FocusedValues {
    /// The terminal store of the focused window, for menu commands.
    @Entry var terminalStore: TerminalStore?
}
