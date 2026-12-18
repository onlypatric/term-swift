import SwiftUI
import AppKit

/// What the window shows in place of the terminal while an SSH tab logs in:
/// the inline Touch ID prompt, the connecting progress, or why it failed.
struct SSHStatusView: View {
    let session: TerminalSession
    let connection: SSHConnection
    let store: TerminalStore
    let theme: AppTheme
    /// Opens the connection in the manager so its details can be fixed.
    let onEdit: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(SSHCredentialStore.self) private var credentials

    private var name: String { connection.credential.displayName }

    var body: some View {
        ZStack {
            switch connection.phase {
            case .authenticating:
                AuthenticationPanel(
                    title: "Log in to \(name)",
                    subtitle: "Unlock the saved password for \(connection.credential.destination).",
                    caption: "Touch the sensor to log in",
                    reason: LocalizedStringResource("log in to \(name) with its saved password"),
                    theme: theme,
                    onSuccess: unlocked
                ) {
                    Button("Cancel") { store.close(session) }
                }
                .transition(.opacity)

            case .connecting, .connected:
                SSHConnectingView(connection: connection, theme: theme) { store.close(session) }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))

            case .failed(let failure):
                SSHFailedView(
                    connection: connection, failure: failure, theme: theme,
                    onRetry: { store.reconnect(session, using: credentials, settings: settings) },
                    onEdit: onEdit,
                    onClose: { store.close(session) }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }

    /// Touch ID / password succeeded: fetch the password and start ssh.
    private func unlocked() {
        guard let password = credentials.storedPassword(for: connection.credential) else {
            connection.fail(.missingPassword)
            return
        }
        session.beginSSH(password: password)
    }
}

// MARK: - Connecting

/// Progress while ssh logs in: a ring that fills as each step finishes, and a
/// checklist underneath. Steps come from ssh's own log, so they are real.
struct SSHConnectingView: View {
    let connection: SSHConnection
    let theme: AppTheme
    let onCancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSpinning = false
    @State private var isPulsing = false
    @State private var isSlow = false

    private var palette: ThemePalette { ThemePalette(theme: theme) }
    private var stepCount: Int { SSHConnection.Step.allCases.count }
    private var isDone: Bool { connection.completedSteps >= stepCount }
    private var progress: CGFloat { CGFloat(connection.completedSteps) / CGFloat(stepCount) }
    private var name: String { connection.credential.displayName }

    var body: some View {
        VStack(spacing: 24) {
            orbit

            VStack(spacing: 10) {
                Group {
                    if isDone {
                        Text("Connected")
                    } else {
                        Text("Connecting to \(name)")
                    }
                }
                .font(palette.title(20))
                .foregroundStyle(palette.primary)
                .squiggleUnderline()
                .lineLimit(1)

                Text(verbatim: "\(connection.credential.destination)\(connection.credential.port == 22 ? "" : ":\(connection.credential.port)")")
                    .font(palette.mono(12))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 11) {
                ForEach(SSHConnection.Step.allCases) { step in
                    StepRow(step: step, completed: connection.completedSteps, palette: palette)
                }
            }
            .padding(.top, 4)

            // Reassure the user when a host is slow, instead of a silent spinner.
            Text("Still trying. This host is slow to answer.")
                .font(.callout)
                .foregroundStyle(palette.secondary)
                .opacity(isSlow && !isDone ? 1 : 0)

            Button("Cancel", action: onCancel)
                .buttonStyle(QuietButtonStyle(palette: palette))
                .opacity(isDone ? 0 : 1)
        }
        .padding(36)
        .frame(maxWidth: 400)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .animation(.smooth(duration: 0.35), value: isDone)
        .animation(.smooth, value: isSlow)
        .task {
            try? await Task.sleep(for: .seconds(8))
            isSlow = true
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isDone ? Text("Connected") : Text("Connecting to \(name)"))
    }

    /// The ring: fills with progress, with a slow pulse and a turning dashed
    /// inner circle so it feels alive even while waiting on the network.
    private var orbit: some View {
        ZStack {
            Circle()
                .stroke(palette.accent.opacity(0.35), lineWidth: 2)
                .scaleEffect(isPulsing ? 1.2 : 1)
                .opacity(isPulsing ? 0 : 1)
            Circle()
                .fill(palette.surface)
            Circle()
                .strokeBorder(palette.rule, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .padding(9)
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
            Circle()
                .trim(from: 0, to: max(0.05, progress))
                .stroke(palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(2)
                .animation(.smooth(duration: 0.6), value: progress)
            Image(systemName: isDone ? "checkmark" : "network")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(palette.accent)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isDone)
        }
        .frame(width: 116, height: 116)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 16).repeatForever(autoreverses: false)) { isSpinning = true }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { isPulsing = true }
        }
    }
}

/// One line of the checklist: a dashed circle, a spinner, or a check.
private struct StepRow: View {
    enum State { case pending, active, done }

    let step: SSHConnection.Step
    let completed: Int
    let palette: ThemePalette

    private var state: State {
        if step.rawValue < completed { .done }
        else if step.rawValue == completed { .active }
        else { .pending }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                switch state {
                case .pending:
                    Circle()
                        .strokeBorder(palette.rule, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                        .frame(width: 14, height: 14)
                case .active:
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                        .tint(palette.accent)
                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette.accent)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .frame(width: 18, height: 18)

            Text(step.title)
                .font(.callout.weight(state == .active ? .semibold : .regular))
                .foregroundStyle(state == .active ? palette.primary : palette.secondary)
                .opacity(state == .pending ? 0.6 : 1)
        }
        .animation(.snappy, value: state)
        .accessibilityElement(children: .combine)
        .accessibilityValue(state == .done ? Text("Done") : state == .active ? Text("In progress") : Text("Waiting"))
    }
}

// MARK: - Failed

/// Shown when a login fails: what happened in plain words, what to try, and
/// the full ssh log for anyone who wants the details.
struct SSHFailedView: View {
    let connection: SSHConnection
    let failure: SSHConnection.Failure
    let theme: AppTheme
    let onRetry: () -> Void
    let onEdit: () -> Void
    let onClose: () -> Void

    @State private var showsLog = false
    @State private var copied = false
    @State private var shake = 0

    private var palette: ThemePalette { ThemePalette(theme: theme) }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(maxWidth: 520)
                    .padding(36)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear { shake += 1 }
    }

    private var content: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(palette.surface)
                Circle()
                    .strokeBorder(palette.danger.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                Image(systemName: "exclamationmark")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(palette.danger)
            }
            .frame(width: 72, height: 72)
            // A short shake draws the eye to the failure.
            .keyframeAnimator(initialValue: CGFloat(0), trigger: shake) { view, dx in
                view.offset(x: dx)
            } keyframes: { _ in
                KeyframeTrack(\.self) {
                    CubicKeyframe(-9, duration: 0.07)
                    CubicKeyframe(9, duration: 0.1)
                    CubicKeyframe(-5, duration: 0.1)
                    CubicKeyframe(0, duration: 0.09)
                }
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(failure.title)
                    .font(palette.title(20))
                    .foregroundStyle(palette.primary)
                    .multilineTextAlignment(.center)
                Text(failure.hint)
                    .foregroundStyle(palette.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\(connection.credential.destination):\(connection.credential.port)")
                    .font(palette.mono(12))
                    .foregroundStyle(palette.secondary.opacity(0.8))
                    .padding(.top, 2)
            }

            HStack(spacing: 10) {
                Button("Try Again", action: onRetry)
                    .primaryButton()
                Button("Edit Connection", action: onEdit)
                    .buttonStyle(QuietButtonStyle(palette: palette))
                Button("Close Tab", action: onClose)
                    .buttonStyle(QuietButtonStyle(palette: palette))
            }
            .padding(.top, 4)

            if !failure.log.isEmpty {
                logSection
            }
        }
    }

    private var logSection: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(.smooth) { showsLog.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(showsLog ? 90 : 0))
                    Text(showsLog ? "Hide Log" : "Show Log")
                }
                .foregroundStyle(palette.secondary)
            }
            .buttonStyle(.plain)

            if showsLog {
                VStack(spacing: 0) {
                    HStack {
                        Text("ssh log")
                            .font(palette.mono(11))
                            .foregroundStyle(palette.secondary)
                        Spacer()
                        Button(action: copyLog) {
                            Label(copied ? "Copied" : "Copy Log",
                                  systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(copied ? palette.accent : palette.secondary)
                        .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                    Divider().overlay(palette.rule)

                    ScrollView {
                        Text(verbatim: failure.log)
                            .font(palette.mono(11))
                            .foregroundStyle(palette.primary.opacity(0.9))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(height: 190)
                    // Start at the end, where the error is.
                    .defaultScrollAnchor(.bottom)
                }
                .background(palette.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.rule, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func copyLog() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(failure.log, forType: .string)
        withAnimation(.snappy) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.snappy) { copied = false }
        }
    }
}

#Preview("Connecting") {
    var credential = SSHCredential()
    credential.name = "Build server"
    credential.host = "build.example.com"
    credential.user = "patric"
    credential.hasPassword = true
    return SSHConnectingView(connection: SSHConnection(credential: credential), theme: .expressive) {}
        .frame(width: 640, height: 520)
        .background(ExpressiveStyle.paper)
        .environment(\.colorScheme, .dark)
}

#Preview("Failed") {
    var credential = SSHCredential()
    credential.name = "Build server"
    credential.host = "build.example.com"
    credential.user = "patric"
    let failure = SSHConnection.Failure(
        title: "The login was rejected",
        hint: "The saved password wasn't accepted. Edit the connection to update it.",
        log: "$ ssh -v -p 22 -- patric@build.example.com\n\ndebug1: Connecting to build.example.com port 22.\ndebug1: Connection established.\npatric@build.example.com: Permission denied (publickey,password).")
    return SSHFailedView(connection: SSHConnection(credential: credential), failure: failure,
                         theme: .expressive, onRetry: {}, onEdit: {}, onClose: {})
        .frame(width: 640, height: 560)
        .background(ExpressiveStyle.paper)
        .environment(\.colorScheme, .dark)
}
