import Foundation
import Observation

/// The life of one SSH login, from unlocking the saved password to being
/// connected (or failing). Owned by the `TerminalSession` that runs `ssh`.
///
/// ssh is started with `-v -E <file>`, so its verbose output lands in a log
/// file instead of the terminal. Tailing that file tells us how far the login
/// got (for the progress screen) and, if it fails, why (for the failure screen).
@Observable
final class SSHConnection {
    enum Phase: Equatable {
        /// Waiting for Touch ID / password before the saved password can be used.
        case authenticating
        /// ssh is running but the session isn't open yet.
        case connecting
        case connected
        case failed(Failure)
    }

    /// Why a connection failed, in plain words, plus the raw log.
    struct Failure: Equatable {
        var title: String
        var hint: String
        var log: String

        static let missingPassword = Failure(
            title: String(localized: "The saved password is missing"),
            hint: String(localized: "It's no longer in your Keychain. Edit the connection and enter it again."),
            log: "")

        static let helperUnavailable = Failure(
            title: String(localized: "Couldn't prepare the login"),
            hint: String(localized: "ShellSwift couldn't write its ssh helper to Application Support."),
            log: "")
    }

    /// What the progress screen shows, in order.
    enum Step: Int, CaseIterable, Identifiable {
        case reach, handshake, login, session

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .reach: String(localized: "Reaching the host")
            case .handshake: String(localized: "Agreeing on encryption")
            case .login: String(localized: "Logging in")
            case .session: String(localized: "Opening your session")
            }
        }
    }

    let credential: SSHCredential
    private(set) var phase: Phase
    /// How many steps are done. The step at this index is the one in progress.
    private(set) var completedSteps = 0

    /// Connections with a saved password log in without touching the terminal,
    /// so they get a progress screen. Others show the terminal straight away
    /// because ssh may be asking for a password or passphrase there.
    var showsProgress: Bool { credential.hasPassword }

    /// Whether the terminal itself should stay hidden behind a status screen.
    var hidesTerminal: Bool {
        switch phase {
        case .authenticating, .failed: true
        case .connecting: showsProgress
        case .connected: false
        }
    }

    var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    /// Waiting for the user or for the server.
    var isWorking: Bool {
        switch phase {
        case .authenticating, .connecting: true
        case .connected, .failed: false
        }
    }

    /// Where the raw ssh output goes.
    @ObservationIgnored let logURL: URL
    @ObservationIgnored private(set) var hasLaunched = false
    @ObservationIgnored private var offset: UInt64 = 0
    @ObservationIgnored private var pending = ""
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private var watcher: Task<Void, Never>?

    init(credential: SSHCredential) {
        self.credential = credential
        phase = credential.hasPassword ? .authenticating : .connecting
        logURL = FileManager.default.temporaryDirectory
            .appending(path: "ShellSwift-ssh", directoryHint: .isDirectory)
            .appending(path: "\(UUID().uuidString).log")
    }

    deinit {
        watcher?.cancel()
        try? FileManager.default.removeItem(at: logURL)
    }

    // MARK: Lifecycle

    /// Called right before ssh starts: prepares the log file and starts watching it.
    func beginConnecting() {
        hasLaunched = true
        let fileManager = FileManager.default
        try? fileManager.createDirectory(
            at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        // Only the user may read it.
        fileManager.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600])

        phase = .connecting
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, self.phase == .connecting else { return }
                self.pollLog()
            }
        }
    }

    func fail(_ failure: Failure) {
        watcher?.cancel()
        phase = .failed(failure)
    }

    /// Called when the ssh process ends. Returns true if that was a failed
    /// login (the tab then stays open to explain), false if it was a normal
    /// end of a session that did connect.
    func processExited(status: Int32?) -> Bool {
        guard isWorking, completedSteps < Step.allCases.count else { return false }
        pollLog()
        watcher?.cancel()
        phase = .failed(Self.diagnose(
            lines: lines, status: status, command: commandLine, hasSavedPassword: credential.hasPassword))
        return true
    }

    /// Stops watching and removes the log. The tab is going away.
    func cleanup() {
        watcher?.cancel()
        try? FileManager.default.removeItem(at: logURL)
    }

    // MARK: Log

    private var commandLine: String {
        "ssh " + credential.arguments(logPath: "<log>", usesSavedPassword: credential.hasPassword).joined(separator: " ")
    }

    /// Reads whatever ssh has written since the last look.
    private func pollLog() {
        guard let handle = try? FileHandle(forReadingFrom: logURL) else { return }
        defer { try? handle.close() }
        try? handle.seek(toOffset: offset)
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return }
        offset += UInt64(data.count)
        pending += String(decoding: data, as: UTF8.self)

        var complete = pending.components(separatedBy: "\n")
        pending = complete.removeLast()
        ingest(complete)
    }

    private func ingest(_ newLines: [String]) {
        for line in newLines {
            lines.append(line)
            advance(for: line.lowercased())
        }
        // Keep memory bounded on chatty connections.
        if lines.count > 600 { lines.removeFirst(lines.count - 600) }
    }

    /// Moves the progress forward when the log shows ssh reached a milestone.
    private func advance(for line: String) {
        let reached: Int?
        if line.contains("entering interactive session") {
            reached = 4
        } else if line.contains("authentication succeeded") || line.contains("authenticated to ") {
            reached = 3
        } else if line.contains("authenticating to ") {
            reached = 2
        } else if line.contains("connection established") {
            reached = 1
        } else {
            reached = nil
        }
        guard let reached, reached > completedSteps else { return }
        completedSteps = reached
        if reached == Step.allCases.count { finishConnecting() }
    }

    private func finishConnecting() {
        guard showsProgress else {
            phase = .connected
            return
        }
        // Linger on the finished state for a moment so the last check is seen
        // before the terminal takes over.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(750))
            guard let self, self.phase == .connecting else { return }
            self.phase = .connected
        }
    }

    // MARK: Diagnosis

    /// Turns ssh's output into a plain explanation.
    private static func diagnose(lines: [String], status: Int32?, command: String,
                                 hasSavedPassword: Bool) -> Failure {
        // ssh's own error messages; the debug lines would match too much.
        let errors = lines.filter { !$0.hasPrefix("debug") && !$0.isEmpty }
        let text = errors.joined(separator: "\n").lowercased()

        let title: String
        let hint: String
        if text.contains("remote host identification has changed") {
            title = String(localized: "The host's identity changed")
            hint = String(localized: "The server was reinstalled, or someone is intercepting the connection. Check ~/.ssh/known_hosts before trusting it.")
        } else if text.contains("host key verification failed") {
            title = String(localized: "The host wasn't trusted")
            hint = String(localized: "You declined its fingerprint, or it doesn't match the one you saved before.")
        } else if text.contains("could not resolve hostname") {
            title = String(localized: "Can't find that host")
            hint = String(localized: "Check the host name for typos and that you're online.")
        } else if text.contains("connection refused") {
            title = String(localized: "The host refused the connection")
            hint = String(localized: "SSH may not be running there, or the port is wrong.")
        } else if text.contains("timed out") {
            title = String(localized: "The host didn't answer")
            hint = String(localized: "It may be offline, behind a firewall, or the address is wrong.")
        } else if text.contains("network is unreachable") || text.contains("no route to host") {
            title = String(localized: "Can't reach that network")
            hint = String(localized: "Check your internet or VPN connection.")
        } else if text.contains("too many authentication failures") {
            title = String(localized: "Too many login attempts")
            hint = String(localized: "Your SSH agent offered several keys first. Set a key file on this connection.")
        } else if text.contains("permission denied") {
            title = String(localized: "The login was rejected")
            hint = hasSavedPassword
                ? String(localized: "The saved password wasn't accepted. Edit the connection to update it.")
                : String(localized: "The server didn't accept your password or key.")
        } else if text.contains("connection closed") || text.contains("connection reset") {
            title = String(localized: "The host hung up")
            hint = String(localized: "It closed the connection before you were logged in.")
        } else {
            title = String(localized: "Couldn't connect")
            hint = errors.last ?? String(localized: "ssh stopped with status \(Int(status ?? -1)).")
        }

        let log = "$ \(command)\n\n" + (lines.isEmpty ? String(localized: "(ssh wrote no output)") : lines.joined(separator: "\n"))
        return Failure(title: title, hint: hint, log: log)
    }
}
