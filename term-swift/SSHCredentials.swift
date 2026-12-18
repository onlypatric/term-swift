import Foundation
import LocalAuthentication
import Observation
import Security

/// A saved SSH connection. Only non-secret details live here; the password (if
/// any) is kept in the Keychain under this credential's `id`.
struct SSHCredential: Identifiable, Codable, Hashable {
    var id = UUID()
    var name = ""
    var host = ""
    var port = 22
    var user = ""
    /// Optional path to a private key (`ssh -i`).
    var identityFile = ""
    /// Whether a password is stored in the Keychain for this connection.
    var hasPassword = false

    /// What to show in lists: the name, or else `user@host`.
    var displayName: String { name.isEmpty ? destination : name }

    var destination: String { user.isEmpty ? host : "\(user)@\(host)" }

    /// Whether the fields are safe to hand to `ssh`. We run ssh without a
    /// shell, but a value starting with "-" would still be read as an option
    /// (e.g. `-oProxyCommand=...`), so those and whitespace are rejected.
    var isValid: Bool {
        func safe(_ value: String) -> Bool {
            !value.hasPrefix("-") && value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        }
        return !host.isEmpty && safe(host) && safe(user) && (1...65535).contains(port)
    }

    /// `host` or `host:port`, for display.
    var hostAndPort: String { port == 22 ? host : "\(host):\(port)" }

    /// Arguments for `/usr/bin/ssh`. Verbose output goes to `logPath` instead
    /// of the terminal: it drives the connection progress and is shown if the
    /// connection fails.
    func arguments(logPath: String, usesSavedPassword: Bool) -> [String] {
        var args = ["-v", "-E", logPath, "-o", "ConnectTimeout=15", "-p", String(port)]
        // A wrong saved password would otherwise be retried three times.
        if usesSavedPassword { args += ["-o", "NumberOfPasswordPrompts=1"] }
        if !identityFile.isEmpty { args += ["-i", (identityFile as NSString).expandingTildeInPath] }
        args += ["--", destination]
        return args
    }
}

/// The saved connections, persisted as JSON in Application Support, plus
/// Keychain access for their passwords.
@Observable
final class SSHCredentialStore {
    private(set) var credentials: [SSHCredential] = []

    @ObservationIgnored private let keychainService = "\(Bundle.main.bundleIdentifier ?? "ShellSwift").ssh"
    /// False for previews, which must not touch the real saved connections.
    @ObservationIgnored private let isPersistent: Bool

    init() {
        isPersistent = true
        load()
    }

    /// An in-memory store for previews.
    init(previewing credentials: [SSHCredential]) {
        isPersistent = false
        self.credentials = credentials
    }

    // MARK: Editing

    /// Adds or updates a connection. A non-nil `password` replaces the stored
    /// one (an empty string removes it); nil leaves it as it was.
    @discardableResult
    func save(_ credential: SSHCredential, password: String?) -> Bool {
        var credential = credential
        if let password {
            if password.isEmpty {
                deletePassword(for: credential.id)
                credential.hasPassword = false
            } else {
                guard storePassword(password, for: credential.id) else { return false }
                credential.hasPassword = true
            }
        }
        if let index = credentials.firstIndex(where: { $0.id == credential.id }) {
            credentials[index] = credential
        } else {
            credentials.append(credential)
        }
        persist()
        return true
    }

    func delete(_ credential: SSHCredential) {
        deletePassword(for: credential.id)
        credentials.removeAll { $0.id == credential.id }
        persist()
    }

    // MARK: Passwords

    /// The stored password, or nil if there is none. This doesn't ask for
    /// authentication itself: callers must have the user pass Touch ID or the
    /// Mac password first (inline, with `AuthenticationPanel` / `InlineTouchID`).
    func storedPassword(for credential: SSHCredential) -> String? {
        guard credential.hasPassword else { return nil }
        return readPassword(for: credential.id)
    }

    private func keychainQuery(for id: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: keychainService,
         kSecAttrAccount: id.uuidString]
    }

    private func storePassword(_ password: String, for id: UUID) -> Bool {
        deletePassword(for: id)
        var item = keychainQuery(for: id)
        item[kSecValueData] = Data(password.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private func readPassword(for id: UUID) -> String? {
        var query = keychainQuery(for: id)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deletePassword(for id: UUID) {
        SecItemDelete(keychainQuery(for: id) as CFDictionary)
    }

    // MARK: Persistence

    private var fileURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "ShellSwift/ssh-connections.json")
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode([SSHCredential].self, from: data) else { return }
        credentials = saved
    }

    private func persist() {
        guard isPersistent, let fileURL else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(credentials) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

/// Lets `ssh` get a saved password without anyone typing it. ssh runs the
/// helper script for every prompt: password prompts are answered from the
/// environment, anything else (like the new-host "yes/no" question) is shown
/// in a small dialog so it still works.
enum SSHAskpass {
    static let passwordVariable = "SHELLSWIFT_SSH_PASSWORD"

    /// Environment entries ("KEY=VALUE") that make ssh answer password prompts
    /// with `password`, or nil if the helper couldn't be written.
    static func environment(password: String) -> [String]? {
        guard let script = writeScript() else { return nil }
        return [
            "SSH_ASKPASS=\(script.path)",
            // Use the helper even though there's a terminal.
            "SSH_ASKPASS_REQUIRE=force",
            "\(passwordVariable)=\(password)",
        ]
    }

    private static func writeScript() -> URL? {
        let fileManager = FileManager.default
        guard let support = try? fileManager.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }
        let directory = support.appending(path: "ShellSwift", directoryHint: .isDirectory)
        let url = directory.appending(path: "ssh-askpass.sh")
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try script.write(to: url, atomically: true, encoding: .utf8)
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url
        } catch {
            return nil
        }
    }

    private static let script = #"""
    #!/bin/sh
    # ShellSwift ssh helper: answers password prompts from the environment.
    case "$1" in
      *[Pp]assphrase*)
        # A key's passphrase isn't the saved login password: ask for it.
        /usr/bin/osascript - "$1" <<'EOF'
    on run argv
      text returned of (display dialog (item 1 of argv) default answer "" with hidden answer with title "ssh")
    end run
    EOF
        ;;
      *[Pp]assword*)
        printf '%s\n' "$SHELLSWIFT_SSH_PASSWORD" ;;
      *)
        # Other questions (e.g. unknown host keys) go to the user.
        /usr/bin/osascript - "$1" <<'EOF'
    on run argv
      text returned of (display dialog (item 1 of argv) default answer "" with title "ssh")
    end run
    EOF
        ;;
    esac
    """#
}
