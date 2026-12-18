import SwiftUI

@main struct MyApp: App {
    @State private var settings = AppSettings()
    @State private var sshCredentials = SSHCredentialStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(settings)
                .environment(sshCredentials)
        }
        .commands {
            TerminalCommands(settings: settings)
        }
    }
}

/// File menu commands that act on the focused window's terminals.
private struct TerminalCommands: Commands {
    let settings: AppSettings
    @FocusedValue(\.terminalStore) private var store

    var body: some Commands {
        // Settings live in a pane of the window, not a separate window.
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                withAnimation(.smooth) { store?.pane = .settings }
            }
            .keyboardShortcut(",")
            .disabled(store == nil)
        }

        CommandGroup(after: .newItem) {
            Button("New Terminal") {
                store?.newSession(settings: settings)
            }
            .keyboardShortcut("t")
            .disabled(store == nil)

            Button("Close Terminal") {
                if let store, let session = store.selectedSession {
                    store.close(session)
                }
            }
            .keyboardShortcut("w", modifiers: [.command, .option])
            .disabled(store?.selectedSession == nil)
        }
    }
}
