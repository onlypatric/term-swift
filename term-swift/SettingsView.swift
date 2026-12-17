import SwiftUI
import UniformTypeIdentifiers

/// The app's Settings window (ShellSwift > Settings…, ⌘,).
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var isChoosingDirectory = false

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section("Appearance") {
                Picker("Theme", selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                .pickerStyle(.radioGroup)

                LabeledContent("Text color") {
                    HStack {
                        ColorPicker("Text color", selection: $settings.foregroundColor, supportsOpacity: false)
                            .labelsHidden()
                        Button("Reset") {
                            settings.foregroundColor = AppSettings.defaultForeground
                        }
                    }
                }
            }

            Section("New Terminals") {
                LabeledContent("Open in") {
                    HStack {
                        Text((settings.defaultDirectory as NSString).abbreviatingWithTildeInPath)
                            .font(.body.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Button("Choose…") { isChoosingDirectory = true }
                    }
                }
                Button("Use Home Folder") {
                    settings.defaultDirectory = NSHomeDirectory()
                }
                .disabled(settings.defaultDirectory == NSHomeDirectory())
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $isChoosingDirectory, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                settings.defaultDirectory = url.path(percentEncoded: false)
            }
        }
    }
}

#Preview {
    SettingsView()
        .environment(AppSettings())
}
