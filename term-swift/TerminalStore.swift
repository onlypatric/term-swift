import SwiftUI
import Observation
import SwiftTerm

/// The terminals in one window and which one is selected.
@Observable
final class TerminalStore {
    private(set) var sessions: [TerminalSession] = []

    var selectedID: TerminalSession.ID? {
        didSet {
            // Leaving a terminal that ran sudo locks it, so coming back to it
            // (e.g. clicking it in the sidebar) asks for Touch ID.
            guard oldValue != selectedID, let oldValue,
                  let previous = sessions.first(where: { $0.id == oldValue })
            else { return }
            previous.lockIfPrivileged()
        }
    }

    var selectedSession: TerminalSession? {
        sessions.first { $0.id == selectedID }
    }

    /// Opens a new terminal using the current settings and selects it.
    @discardableResult
    func newSession(settings: AppSettings) -> TerminalSession {
        let session = TerminalSession(
            directory: settings.resolvedDefaultDirectory,
            foreground: settings.nsForegroundColor
        )
        // Remove the terminal from the sidebar when its shell exits.
        session.onExit = { [weak self, weak session] in
            guard let self, let session else { return }
            self.remove(session)
        }
        sessions.append(session)
        selectedID = session.id
        return session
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

    /// Applies settings that affect running terminals.
    func apply(_ settings: AppSettings) {
        let color = settings.nsForegroundColor
        for session in sessions {
            session.terminalView.nativeForegroundColor = color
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

extension FocusedValues {
    /// The terminal store of the focused window, for menu commands.
    @Entry var terminalStore: TerminalStore?
}
