import Foundation

/// Shell integration for zsh.
///
/// zsh doesn't report its working directory or command exit status to the
/// terminal on its own. To get that, we launch it with `ZDOTDIR` pointing at a
/// small directory of startup files that (1) forward to the user's real startup
/// files and (2) install hooks that emit OSC 7 (working directory) and
/// OSC 133;D (command finished, with exit status).
enum ZshIntegration {
    /// Extra environment entries ("KEY=VALUE") for launching zsh, or nil if the
    /// integration files couldn't be written (the shell then runs unmodified).
    static func environment() -> [String]? {
        let hostEnvironment = ProcessInfo.processInfo.environment
        let home = hostEnvironment["HOME"] ?? NSHomeDirectory()
        let userZdotdir = hostEnvironment["ZDOTDIR"] ?? home

        guard let directory = writeIntegrationFiles() else { return nil }
        return [
            "ZDOTDIR=\(directory.path)",
            "SHELLSWIFT_USER_ZDOTDIR=\(userZdotdir)",
            "SHELLSWIFT_INTEGRATION_DIR=\(directory.path)",
        ]
    }

    /// Writes the startup files to Application Support, replacing any previous copy.
    private static func writeIntegrationFiles() -> URL? {
        let fileManager = FileManager.default
        guard let support = try? fileManager.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ) else { return nil }

        let directory = support.appending(path: "ShellSwift/zsh", directoryHint: .isDirectory)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let files = [".zshenv": forwardingScript(".zshenv"),
                         ".zprofile": forwardingScript(".zprofile"),
                         ".zshrc": zshrc]
            for (name, contents) in files {
                try contents.write(to: directory.appending(path: name), atomically: true, encoding: .utf8)
            }
            return directory
        } catch {
            return nil
        }
    }

    /// A startup file that just sources the user's file of the same name.
    private static func forwardingScript(_ name: String) -> String {
        """
        # ShellSwift shell integration: forwards to your real \(name).
        [[ -r "$SHELLSWIFT_USER_ZDOTDIR/\(name)" ]] && source "$SHELLSWIFT_USER_ZDOTDIR/\(name)"
        """
    }

    private static let zshrc = #"""
    # ShellSwift shell integration.

    # Restore ZDOTDIR so history, .zlogin and everything else use the user's real location.
    if [[ "$SHELLSWIFT_USER_ZDOTDIR" == "$HOME" ]]; then
      unset ZDOTDIR
    else
      ZDOTDIR="$SHELLSWIFT_USER_ZDOTDIR"
    fi
    # /etc/zshrc may already have pointed HISTFILE into the integration directory.
    [[ "$HISTFILE" == "$SHELLSWIFT_INTEGRATION_DIR"/* ]] && HISTFILE="${ZDOTDIR:-$HOME}/.zsh_history"

    # Load the user's real configuration.
    [[ -r "${ZDOTDIR:-$HOME}/.zshrc" ]] && source "${ZDOTDIR:-$HOME}/.zshrc"

    # Report the working directory (OSC 7), the command being run
    # (OSC 133;C;cmdline_url=, as in kitty) and its exit status (OSC 133;D).
    __shellswift_urlencode() {
      # LC_ALL=C makes indexing byte-wise, so UTF-8 is percent-encoded per byte.
      # `printf -v` avoids forking a subshell per encoded character.
      local LC_ALL=C str="$1" out="" c hex i
      for (( i = 1; i <= ${#str}; i++ )); do
        c="${str[i]}"
        case "$c" in
          [a-zA-Z0-9/._~-]) out+="$c" ;;
          *) printf -v hex '%%%02X' "'$c"; out+="$hex" ;;
        esac
      done
      print -rn -- "$out"
    }

    __shellswift_preexec() {
      __shellswift_ran=1
      printf '\e]133;C;cmdline_url=%s\a' "$(__shellswift_urlencode "$1")"
    }

    __shellswift_precmd() {
      local ec=$?   # must stay the first statement: it captures the last command's status
      if [[ -n "$__shellswift_ran" ]]; then
        printf '\e]133;D;%d\a' "$ec"
        __shellswift_ran=
      fi
      printf '\e]7;file://%s%s\a' "$HOST" "$(__shellswift_urlencode "$PWD")"
    }

    autoload -Uz add-zsh-hook
    add-zsh-hook preexec __shellswift_preexec
    # Run first among precmd hooks so $? isn't clobbered by prompt frameworks.
    precmd_functions=(__shellswift_precmd ${precmd_functions:#__shellswift_precmd})

    unset SHELLSWIFT_USER_ZDOTDIR SHELLSWIFT_INTEGRATION_DIR
    """#
}
