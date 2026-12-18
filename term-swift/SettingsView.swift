import SwiftUI
import UniformTypeIdentifiers

/// Settings, shown as a pane of the window (sidebar footer, or ⌘,) in the
/// Expressive look, like the SSH connections manager. The window theme only
/// changes the terminal area; panes like this one keep their own look.
struct SettingsPane: View {
    let theme: AppTheme

    @Environment(AppSettings.self) private var settings
    @State private var isChoosingDirectory = false

    private var palette: ThemePalette { ThemePalette(theme: theme) }

    /// History sizes offered, in lines. 0 turns scrollback off.
    private let scrollbackPresets = [0, 1_000, 5_000, 10_000, 50_000, 100_000]

    var body: some View {
        @Bindable var settings = settings

        VStack(spacing: 0) {
            PaneHeader(title: "Settings", palette: palette)

            ScrollView {
                VStack(spacing: 16) {
                    PaneCard("Appearance", symbol: "paintpalette", palette: palette) {
                        appearance(settings: $settings)
                    }
                    PaneCard("Scrollback", symbol: "text.line.first.and.arrowtriangle.forward", palette: palette) {
                        scrollback(settings: $settings)
                    }
                    PaneCard("New Terminals", symbol: "folder", palette: palette) {
                        newTerminals(settings: $settings)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The Expressive look is dark whatever the system appearance.
        .environment(\.colorScheme, .dark)
        .fileImporter(isPresented: $isChoosingDirectory, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                settings.defaultDirectory = url.path(percentEncoded: false)
            }
        }
    }

    // MARK: Appearance

    private func appearance(settings: Bindable<AppSettings>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Terminal window")
                    .font(.caption)
                    .foregroundStyle(palette.secondary)
                HStack(spacing: 12) {
                    ForEach(AppTheme.allCases) { option in
                        ThemeTile(theme: option, isSelected: settings.wrappedValue.theme == option, palette: palette) {
                            withAnimation(.smooth) { settings.wrappedValue.theme = option }
                        }
                    }
                }
            }

            HStack {
                Text("Text color")
                    .foregroundStyle(palette.primary)
                Spacer()
                ColorPicker("Text color", selection: settings.foregroundColor, supportsOpacity: false)
                    .labelsHidden()
                Button("Reset") {
                    settings.wrappedValue.foregroundColor = AppSettings.defaultForeground
                }
                .buttonStyle(QuietButtonStyle(palette: palette))
            }
        }
    }

    // MARK: Scrollback

    private func scrollback(settings: Bindable<AppSettings>) -> some View {
        let lines = settings.wrappedValue.scrollbackLines
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(lines == 0 ? String(localized: "Off") : lines.formatted())
                    .font(palette.title(26))
                    .foregroundStyle(palette.primary)
                    .contentTransition(.numericText())
                if lines > 0 {
                    Text("lines of history")
                        .foregroundStyle(palette.secondary)
                }
            }

            HStack(spacing: 8) {
                ForEach(scrollbackPresets, id: \.self) { preset in
                    Button {
                        withAnimation(.snappy) { settings.wrappedValue.scrollbackLines = preset }
                    } label: {
                        Text(preset == 0 ? String(localized: "Off") : preset.formatted())
                            .font(palette.mono(12))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ChipButtonStyle(isSelected: lines == preset, palette: palette))
                }
            }

            Text("How much output each terminal remembers above the screen. It applies to open terminals right away; lowering it drops their oldest lines. Bigger histories use more memory.")
                .font(.caption)
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: New terminals

    private func newTerminals(settings: Bindable<AppSettings>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Open in")
                .font(.caption)
                .foregroundStyle(palette.secondary)
            HStack(spacing: 10) {
                Text((settings.wrappedValue.defaultDirectory as NSString).abbreviatingWithTildeInPath)
                    .font(palette.mono(14))
                    .foregroundStyle(palette.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.rule, lineWidth: 1)
                    }
                Button("Choose…") { isChoosingDirectory = true }
                    .buttonStyle(QuietButtonStyle(palette: palette))
            }
            Button("Use Home Folder") {
                settings.wrappedValue.defaultDirectory = NSHomeDirectory()
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.accent)
            .disabled(settings.wrappedValue.defaultDirectory == NSHomeDirectory())
            .opacity(settings.wrappedValue.defaultDirectory == NSHomeDirectory() ? 0.4 : 1)
        }
    }
}

// MARK: - Pieces

/// A selectable theme: a little picture of the window, and its name.
private struct ThemeTile: View {
    let theme: AppTheme
    let isSelected: Bool
    let palette: ThemePalette
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                swatch
                    .frame(height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(theme.displayName)
                    .font(palette.title(14))
                    .foregroundStyle(palette.primary)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(palette.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? palette.accent : (isHovering ? palette.accent.opacity(0.5) : palette.rule),
                        style: StrokeStyle(lineWidth: isSelected ? 1.5 : 1, dash: isSelected ? [] : [4, 3]))
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette.accent)
                        .background(Circle().fill(ExpressiveStyle.paper))
                        .padding(6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovering = hovering }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var swatch: some View {
        switch theme {
        case .glassClear, .glassRegular:
            // A bright backdrop with a pane of glass over it.
            ZStack {
                LinearGradient(colors: [.indigo, .teal, .mint], startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle()
                    .fill(theme == .glassClear ? .ultraThinMaterial : .regularMaterial)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(alignment: .topLeading) { promptLine.padding(16) }
            }
        case .expressive:
            ZStack(alignment: .topLeading) {
                ExpressiveStyle.paper
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: "~")
                        .font(ExpressiveStyle.titleFont(size: 13))
                        .foregroundStyle(ExpressiveStyle.cream)
                    Squiggle()
                        .stroke(ExpressiveStyle.oliveInk, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .frame(width: 26, height: 4)
                    promptLine
                }
                .padding(10)
            }
        }
    }

    private var promptLine: some View {
        Text(verbatim: "$ ls")
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(.white.opacity(0.85))
    }
}

/// A pill for picking one of a few preset values.
private struct ChipButtonStyle: ButtonStyle {
    let isSelected: Bool
    let palette: ThemePalette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? ExpressiveStyle.paper : palette.primary)
            .padding(.vertical, 7)
            .background {
                Capsule().fill(isSelected ? palette.accent : palette.field)
            }
            .overlay {
                Capsule().strokeBorder(
                    isSelected ? Color.white.opacity(0.18) : palette.rule,
                    style: StrokeStyle(lineWidth: 1, dash: isSelected ? [] : [3, 2]))
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

#Preview("Settings, Glass") {
    SettingsPane(theme: .glassClear)
        .environment(AppSettings(defaults: UserDefaults(suiteName: "ShellSwiftPreview") ?? .standard))
        .frame(width: 760, height: 700)
        .background(Color.gray.opacity(0.4))
}

#Preview("Settings, Expressive") {
    SettingsPane(theme: .expressive)
        .environment(AppSettings(defaults: UserDefaults(suiteName: "ShellSwiftPreview") ?? .standard))
        .frame(width: 760, height: 700)
        .background(ExpressiveStyle.paper)
}
