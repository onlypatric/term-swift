import AppKit
import Observation
import SwiftTerm

/// One running shell. The session owns its terminal view (and therefore its
/// process), so the shell keeps running while another terminal is selected in
/// the sidebar; SwiftUI only hosts the view while it's visible.
///
/// Also tracks state the shell reports: its working directory and the exit
/// status of the last command, fed by OSC 7 and OSC 133;D sequences that
/// `ZshIntegration` makes zsh emit.
@Observable
final class TerminalSession: NSObject, Identifiable, LocalProcessTerminalViewDelegate {
    let id = UUID()

    /// Absolute path of the shell's current directory, once reported.
    private(set) var currentDirectory: String?
    /// Exit status of the last command that ran, or nil before any command has run.
    private(set) var lastExitCode: Int?
    /// The command line currently running, or nil when the shell is at its prompt.
    private(set) var runningCommand: String?
    /// The most recently finished command line.
    private(set) var lastCommand: String?

    /// The running command, or else the last one that ran.
    var recentCommand: String? { runningCommand ?? lastCommand }

    /// Whether any command in this terminal has used sudo (or doas/su). Once
    /// set, it stays set for the terminal's lifetime.
    private(set) var hasUsedPrivilege = false
    /// Whether the terminal is hidden behind a Touch ID lock.
    private(set) var isLocked = false

    /// Whether the user asked this terminal to lock every time they leave it.
    private(set) var isLockArmed = false

    /// Whether leaving this terminal locks it: it ran sudo, the user armed the
    /// lock, or it's a logged-in SSH session (those always lock).
    var locksWhenLeft: Bool {
        hasUsedPrivilege || isLockArmed || ssh?.phase == .connected
    }

    /// Turns "lock when I leave" on or off. Doesn't lock the terminal now.
    func toggleLockArmed() {
        isLockArmed.toggle()
    }

    /// Locks the terminal if it's one that locks. Called when the user leaves
    /// it: switching terminals, opening a pane, or leaving the window.
    func lockOnLeave() {
        if locksWhenLeft { isLocked = true }
    }

    /// Unlocks after a successful authentication.
    func unlock() {
        isLocked = false
    }

    /// Whether a command line runs something with elevated privileges. Errs on
    /// the side of locking: any word that is (or is a path to) sudo, doas or su
    /// counts, including inside pipelines, `&&` chains and subshells.
    nonisolated static func usesPrivilege(_ command: String) -> Bool {
        let separators = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: ";|&()`$\"'{}"))
        return command.components(separatedBy: separators).contains { word in
            ["sudo", "doas", "su"].contains((word as NSString).lastPathComponent)
        }
    }

    /// Called when the shell process exits.
    @ObservationIgnored var onExit: (() -> Void)?

    @ObservationIgnored let terminalView: MetalTerminalView
    /// Keeps the OSC observation alive; it cancels when deallocated.
    @ObservationIgnored private var oscObservation: TerminalOscObservation?

    /// Set for terminals that run `ssh` instead of a local shell. ssh starts
    /// once the saved password (if any) is unlocked, see `beginSSH`. The tab
    /// ends when the connection ends, unless the login failed: then it stays
    /// open to explain why.
    let ssh: SSHConnection?

    /// Name of the remote connection, if this is an SSH terminal.
    var sshTitle: String? { ssh?.credential.displayName }

    init(directory: String, foreground: NSColor, scrollback: Int = AppSettings.defaultScrollback, ssh: SSHConnection? = nil) {
        self.ssh = ssh
        terminalView = MetalTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500),options: TerminalOptions(scrollback: scrollback))
        currentDirectory = directory
        super.init()

        terminalView.processDelegate = self
        terminalView.font = TerminalDefaults.font
        // Let the keyboard layout compose Option characters (Option+5 -> "~" on an
        // Italian layout, etc.) instead of sending ESC-prefixed Meta sequences.
        // Option still acts as Meta on non-text keys, so Option+Arrow and
        // Option+Delete keep moving/deleting by word.
        terminalView.optionAsMetaKey = false
        terminalView.optionAsMetaKeyForFunctionalKeys = true
        // Clear, so the window's glass or themed background shows through.
        terminalView.nativeBackgroundColor = .clear
        terminalView.nativeForegroundColor = foreground

        // Watch for the working directory (OSC 7) and command exit status
        // (OSC 133). The events arrive on a private queue, so hop to the main actor.
        // Held weakly: the session owns the observation, so a strong reference
        // would form a cycle and the session (and its shell) would never be freed.
        let weakSelf = WeakReference(self)
        oscObservation = terminalView.observeOscEvents(codes: [7, 133]) { event in
            Task { @MainActor in
                weakSelf.value?.handleOSC(code: event.code, payload: event.payload)
            }
        }

        // SSH terminals start later, from `beginSSH`.
        if ssh == nil { startShell(in: directory) }
    }

    /// Starts ssh. With a `password`, ssh gets it through a helper instead of
    /// asking on the terminal. The caller must have authenticated the user
    /// first when the password came from the Keychain.
    func beginSSH(password: String?) {
        guard let ssh, !ssh.hasLaunched else { return }

        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        if let password {
            guard let askpass = SSHAskpass.environment(password: password) else {
                ssh.fail(.helperUnavailable)
                return
            }
            environment += askpass
        }

        ssh.beginConnecting()
        terminalView.startProcess(
            executable: "/usr/bin/ssh",
            args: ssh.credential.arguments(logPath: ssh.logURL.path, usesSavedPassword: password != nil),
            environment: environment,
            execName: nil,
            currentDirectory: currentDirectory ?? NSHomeDirectory()
        )
    }

    private func startShell(in directory: String) {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let shellName = (shell as NSString).lastPathComponent

        // Same defaults SwiftTerm uses when no environment is given.
        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        if shellName == "zsh", let integration = ZshIntegration.environment() {
            environment += integration
        }

        terminalView.startProcess(
            executable: shell,
            args: [],
            environment: environment,
            // Launch as a login shell (argv[0] prefixed with "-") so profile files load.
            execName: "-" + shellName,
            currentDirectory: directory
        )
    }

    /// Ends the shell process.
    func terminate() {
        terminalView.terminate()
        ssh?.cleanup()
    }

    // MARK: Display

    /// The directory for display, with the home directory shown as `~`.
    var displayPath: String {
        if let sshTitle { return sshTitle }
        guard let currentDirectory else { return "ShellSwift" }
        return (currentDirectory as NSString).abbreviatingWithTildeInPath
    }

    /// Short name for the sidebar: the last path component, or `~` for home.
    var shortName: String {
        if let sshTitle { return sshTitle }
        let path = displayPath
        if path == "~" || path == "/" { return path }
        return (path as NSString).lastPathComponent
    }

    // MARK: OSC handling

    func handleOSC(code: Int, payload: [UInt8]) {
        guard let text = String(bytes: payload, encoding: .utf8) else { return }
        switch code {
        case 7:
            // OSC 7 payload is a file URL: file://host/percent-encoded-path
            if let url = URL(string: text), url.isFileURL {
                currentDirectory = url.path(percentEncoded: false)
            }
        case 133:
            let fields = text.split(separator: ";", omittingEmptySubsequences: false)
            switch fields.first {
            case "C":
                // OSC 133;C;cmdline_url=<percent-encoded command> marks a command starting.
                let prefix = "cmdline_url="
                if let field = fields.dropFirst().first(where: { $0.hasPrefix(prefix) }),
                   let command = String(field.dropFirst(prefix.count)).removingPercentEncoding {
                    runningCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
                    if Self.usesPrivilege(command) { hasUsedPrivilege = true }
                }
            case "D":
                // OSC 133;D;<exit code> marks the end of a command.
                if fields.count >= 2, let status = Int(fields[1]) {
                    lastExitCode = status
                }
                if let runningCommand { lastCommand = runningCommand }
                runningCommand = nil
            default:
                break
            }
        default:
            break
        }
    }

    // MARK: LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        // A login that failed keeps its tab, to show what went wrong.
        if let ssh, ssh.processExited(status: exitCode) { return }
        onExit?()
    }
}

/// A weak reference that can be captured by `@Sendable` closures. The referenced
/// session is main-actor isolated and only read on the main actor.
private final class WeakReference<Value: AnyObject>: @unchecked Sendable {
    weak var value: Value?
    init(_ value: Value) { self.value = value }
}
