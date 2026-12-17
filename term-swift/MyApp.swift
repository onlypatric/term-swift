import SwiftUI

@main struct MyApp: App {
    @State private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(settings)
        }
        .commands {
            TerminalCommands(settings: settings)
        }

        // Adds "Settings…" (⌘,) to the app menu.
        Settings {
            SettingsView()
                .environment(settings)
        }
    }
}

/// File menu commands that act on the focused window's terminals.
private struct TerminalCommands: Commands {
    let settings: AppSettings
    @FocusedValue(\.terminalStore) private var store

    var body: some Commands {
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
