import SwiftUI
import Observation

/// The visual theme of terminal windows.
enum AppTheme: String, CaseIterable, Identifiable {
    /// Highly transparent Liquid Glass.
    case glassClear
    /// Frostier, more opaque Liquid Glass.
    case glassRegular
    /// A handcrafted look: warm ink gradient and a serif title bar.
    case expressive

    var id: String { rawValue }

    var displayName: LocalizedStringKey {
        switch self {
        case .glassClear: "Glass Clear"
        case .glassRegular: "Glass Regular"
        case .expressive: "Expressive"
        }
    }

    /// Whether the window uses the Liquid Glass background.
    var usesGlass: Bool { self != .expressive }
}

/// User preferences, persisted to `UserDefaults` and shared by every window
/// and the Settings window.
@Observable
final class AppSettings {
    private enum Key {
        static let foreground = "terminalForegroundRGBA"
        static let directory = "defaultDirectory"
        static let theme = "theme"
        static let scrollback = "scrollbackLines"
    }

    private let defaults: UserDefaults

    /// Default text color for terminals (programs can still set their own colors).
    var foregroundColor: Color {
        didSet { defaults.set(Self.components(of: foregroundColor), forKey: Key.foreground) }
    }

    /// Directory new terminals open in.
    var defaultDirectory: String {
        didSet { defaults.set(defaultDirectory, forKey: Key.directory) }
    }

    var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: Key.theme) }
    }

    /// Lines of history each terminal keeps above the screen. 0 turns it off.
    /// Applies to open terminals immediately.
    var scrollbackLines: Int {
        didSet {
            let clamped = Self.clampScrollback(scrollbackLines)
            if clamped != scrollbackLines { scrollbackLines = clamped; return }
            defaults.set(scrollbackLines, forKey: Key.scrollback)
        }
    }

    static let maxScrollback = 100_000

    private static func clampScrollback(_ lines: Int) -> Int { min(max(lines, 0), maxScrollback) }
    static let defaultScrollback = 1_000

    static let defaultForeground = Color(white: 0.9)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let rgba = defaults.array(forKey: Key.foreground) as? [Double], rgba.count == 4 {
            foregroundColor = Color(.sRGB, red: rgba[0], green: rgba[1], blue: rgba[2], opacity: rgba[3])
        } else {
            foregroundColor = Self.defaultForeground
        }
        defaultDirectory = defaults.string(forKey: Key.directory) ?? NSHomeDirectory()
        theme = defaults.string(forKey: Key.theme).flatMap(AppTheme.init(rawValue:)) ?? .glassClear
        let savedScrollback = defaults.object(forKey: Key.scrollback) as? Int ?? Self.defaultScrollback
        scrollbackLines = Self.clampScrollback(savedScrollback)
    }

    /// The directory to open new terminals in: the configured one if it still
    /// exists, otherwise the home directory.
    var resolvedDefaultDirectory: String {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: defaultDirectory, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return defaultDirectory
        }
        return NSHomeDirectory()
    }

    /// The foreground color as an AppKit color for SwiftTerm.
    var nsForegroundColor: NSColor { NSColor(foregroundColor) }

    /// sRGB components for storage.
    private static func components(of color: Color) -> [Double] {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        return [ns.redComponent, ns.greenComponent, ns.blueComponent, ns.alphaComponent].map(Double.init)
    }
}
