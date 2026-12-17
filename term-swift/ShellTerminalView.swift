import SwiftUI
import SwiftTerm

/// A `LocalProcessTerminalView` that switches to SwiftTerm's Metal renderer once
/// it is in a window. The Metal renderer rasterizes glyphs at the display's
/// backing scale, which keeps text sharp on Retina screens. Metal setup requires
/// a window, so it can't happen at creation.
final class MetalTerminalView: LocalProcessTerminalView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        if !isUsingMetalRenderer {
            // On failure (e.g. no Metal support) we keep the CoreGraphics renderer.
            try? setUseMetal(true)
        }
        // Focus the terminal whenever it's shown, e.g. after switching terminals.
        window.makeFirstResponder(self)
    }

    // The window uses `isMovableByWindowBackground`, and AppKit treats non-opaque
    // views (which a transparent terminal is) as draggable window background.
    // Without this, a click starts a window drag and never reaches the terminal,
    // so it can't take focus or select text.
    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        // The Metal surface is a non-opaque subview with the same drag behavior;
        // send clicks on it to the terminal view itself.
        if let hit, hit !== self, NSStringFromClass(type(of: hit)).contains("Metal") {
            return self
        }
        return hit
    }
}

/// Shows a session's terminal view in SwiftUI.
///
/// The session owns the terminal view, so this wraps it in a fresh container
/// each time. SwiftUI may create the next host before tearing down the previous
/// one; with a container, tearing down an old host can't pull the terminal out
/// of the new one.
struct ShellTerminalView: NSViewRepresentable {
    let session: TerminalSession
    let foreground: NSColor

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        let terminal = session.terminalView
        terminal.removeFromSuperview()
        terminal.frame = container.bounds
        terminal.autoresizingMask = [.width, .height]
        container.addSubview(terminal)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        let terminal = session.terminalView
        if terminal.nativeForegroundColor != foreground {
            terminal.nativeForegroundColor = foreground
        }
    }
}
