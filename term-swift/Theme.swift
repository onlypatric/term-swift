import SwiftUI

/// The Expressive look: warm near-black paper, cream serif headings, olive
/// accents and hand-drawn details (squiggle underlines, dashed outlines).
/// The sidebar always uses it.
enum ExpressiveStyle {
    // MARK: Palette

    /// Warm near-black background.
    static let paper = Color(red: 0.114, green: 0.110, blue: 0.098)
    /// Slightly raised surface for cards and selected rows.
    static let raised = Color(red: 0.165, green: 0.161, blue: 0.145)
    /// Cream for headings and primary text.
    static let cream = Color(red: 0.929, green: 0.902, blue: 0.839)
    /// Muted beige for secondary text.
    static let muted = Color(red: 0.659, green: 0.631, blue: 0.576)
    /// Olive fill for buttons and highlights.
    static let olive = Color(red: 0.663, green: 0.710, blue: 0.467)
    /// Deeper olive for strokes such as the squiggle underline.
    static let oliveInk = Color(red: 0.549, green: 0.604, blue: 0.369)
    /// Soft brick red for failures.
    static let brick = Color(red: 0.784, green: 0.400, blue: 0.310)
    /// Dashed outlines and hairlines.
    static let rule = Color(red: 0.290, green: 0.282, blue: 0.259)

    // MARK: Fonts

    /// Fraunces if installed, otherwise the terminal's monospaced font.
    static func titleFont(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        if NSFont(name: "Fraunces-Regular", size: size) != nil {
            return .custom("Fraunces", size: size).weight(weight)
        }
        if NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: TerminalDefaults.fontFamily]),
                  size: size) != nil {
            return .custom(TerminalDefaults.fontFamily, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }

    /// Monospaced font for commands and paths.
    static func monoFont(size: CGFloat) -> Font {
        .custom(TerminalDefaults.fontFamily, size: size)
    }
}

/// A hand-drawn wavy underline, like a pen stroke under a heading.
struct Squiggle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        let amplitude = rect.height / 2
        path.move(to: CGPoint(x: rect.minX, y: midY + amplitude * 0.2))
        // Uneven waves read as handmade rather than mechanical.
        let waves: [(x: CGFloat, dy: CGFloat)] = [(0.22, -1.0), (0.48, 0.7), (0.74, -0.8), (1.0, 0.3)]
        var previousX: CGFloat = 0
        for wave in waves {
            let controlX = rect.minX + rect.width * (previousX + wave.x) / 2
            path.addQuadCurve(
                to: CGPoint(x: rect.minX + rect.width * wave.x, y: midY + amplitude * wave.dy * 0.3),
                control: CGPoint(x: controlX, y: midY + amplitude * wave.dy))
            previousX = wave.x
        }
        return path
    }
}

extension View {
    /// Underlines the view with an olive hand-drawn squiggle.
    func squiggleUnderline() -> some View {
        overlay(alignment: .bottom) {
            Squiggle()
                .stroke(ExpressiveStyle.oliveInk, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(height: 5)
                .padding(.horizontal, 2)
                // Short titles like "~" would otherwise get a tiny wiggle.
                .frame(minWidth: 44)
                .offset(y: 7)
                .accessibilityHidden(true)
        }
    }
}

/// An olive filled button with dark text, as in the Expressive look.
struct OliveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(ExpressiveStyle.paper)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(ExpressiveStyle.olive, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                // A light top edge gives the button a slightly pressed-paper feel.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Colors and fonts for the app's own panes (SSH connections, settings, locks):
/// always the Expressive look. The window theme only decides whether cards are
/// opaque paper (Expressive) or translucent, so the glass shows through.
struct ThemePalette {
    let theme: AppTheme

    private var isTranslucent: Bool { theme.usesGlass }

    var primary: Color { ExpressiveStyle.cream }
    var secondary: Color { ExpressiveStyle.muted }
    var accent: Color { ExpressiveStyle.olive }
    var danger: Color { ExpressiveStyle.brick }
    /// Cards and raised surfaces.
    var surface: Color { isTranslucent ? ExpressiveStyle.raised.opacity(0.78) : ExpressiveStyle.raised }
    /// Text fields and wells, sunk below a card.
    var field: Color { isTranslucent ? ExpressiveStyle.paper.opacity(0.6) : ExpressiveStyle.paper }
    var rule: Color { isTranslucent ? ExpressiveStyle.rule.opacity(1.4) : ExpressiveStyle.rule }

    func title(_ size: CGFloat) -> Font { ExpressiveStyle.titleFont(size: size) }
    func mono(_ size: CGFloat) -> Font { ExpressiveStyle.monoFont(size: size) }
}

/// A hand-drawn dashed outline button, the quiet counterpart to `OliveButtonStyle`.
struct QuietButtonStyle: ButtonStyle {
    let palette: ThemePalette
    var isDestructive = false

    func makeBody(configuration: Configuration) -> some View {
        let tint = isDestructive ? palette.danger : palette.primary
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(tint.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

extension View {
    /// The main action: an olive filled button.
    func primaryButton() -> some View {
        buttonStyle(OliveButtonStyle())
    }
}

/// Shared terminal defaults.
enum TerminalDefaults {
    static let fontFamily = "JetBrainsMono Nerd Font"
    static let fontSize: CGFloat = 13

    /// The configured family, falling back to the system monospaced font.
    static var font: NSFont {
        NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: fontFamily]), size: fontSize)
            ?? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }
}
