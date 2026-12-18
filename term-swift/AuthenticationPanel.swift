import SwiftUI
import LocalAuthentication

/// Shared pieces of the Touch ID / password checks. Touch ID runs inline in
/// the window (no system alert); the password fallback uses the standard
/// system prompt, e.g. with the lid closed or no Touch ID sensor.
enum Authentication {
    /// Whether Touch ID (or an Apple Watch) can authenticate right now. It
    /// changes with the lid or a Magic Keyboard being connected.
    static func canUseTouchID() -> Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometricsOrCompanion, error: nil)
    }

    /// Asks for the Mac's password (Touch ID is also accepted by the system prompt).
    static func authenticateWithPassword(reason: LocalizedStringResource) async throws -> Bool {
        try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: reason))
    }

    /// A short, friendly explanation for a failed authentication.
    static func message(for error: any Error) -> String {
        switch (error as? LAError)?.code {
        case .userCancel, .systemCancel, .appCancel: String(localized: "Cancelled.")
        case .biometryNotAvailable, .biometryNotEnrolled: String(localized: "Touch ID isn't available. Use your password instead.")
        case .biometryLockout: String(localized: "Touch ID is locked. Use your password instead.")
        default: String(localized: "Couldn't unlock. Try again.")
        }
    }
}

/// The inline Touch ID control inside a ring with a slow pulse, like a target
/// for your finger. Always in the Expressive look (olive on warm paper),
/// whatever the theme. Recreate it (e.g. with `.id`) to start a new evaluation.
struct TouchIDTarget: View {
    let reason: LocalizedStringResource
    var size: CGFloat = 112
    let onSuccess: () -> Void
    let onFailure: (any Error) -> Void

    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var inset: CGFloat { size * 0.0625 }

    var body: some View {
        ZStack {
            // Outer pulse: draws the eye without being noisy.
            Circle()
                .stroke(ExpressiveStyle.olive.opacity(0.35), lineWidth: 2)
                .scaleEffect(isPulsing ? 1.18 : 1)
                .opacity(isPulsing ? 0 : 1)
            Circle()
                .fill(ExpressiveStyle.raised)
            Circle()
                .strokeBorder(ExpressiveStyle.olive, lineWidth: 1.5)
            Circle()
                .strokeBorder(ExpressiveStyle.oliveInk.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .padding(inset)

            LocalAuthenticationView(reason: Text(reason)) { result in
                switch result {
                case .success: onSuccess()
                case .failure(let error): onFailure(error)
                }
            } label: {
                EmptyView()
            }
            // Smaller than the rings, so they frame the fingerprint rather
            // than overlap it.
            .controlSize(size < 80 ? .small : .regular)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                isPulsing = true
            }
        }
    }
}

/// A full-pane prompt: a title, the Touch ID target, and a "Use Password…"
/// fallback. Used when a terminal that ran sudo is locked and when logging in
/// with a saved SSH password. `extra` adds buttons next to the fallback.
struct AuthenticationPanel<Extra: View>: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let caption: LocalizedStringKey
    let reason: LocalizedStringResource
    let theme: AppTheme
    let onSuccess: () -> Void
    let extra: Extra

    /// Bumped to recreate the Touch ID view, which starts a fresh evaluation.
    @State private var attempt = 0
    @State private var failureMessage: String?
    @State private var touchIDAvailable = Authentication.canUseTouchID()

    init(title: LocalizedStringKey, subtitle: LocalizedStringKey, caption: LocalizedStringKey,
         reason: LocalizedStringResource, theme: AppTheme, onSuccess: @escaping () -> Void,
         @ViewBuilder extra: () -> Extra) {
        self.title = title
        self.subtitle = subtitle
        self.caption = caption
        self.reason = reason
        self.theme = theme
        self.onSuccess = onSuccess
        self.extra = extra()
    }

    private var palette: ThemePalette { ThemePalette(theme: theme) }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text(title)
                    .font(palette.title(20))
                    .foregroundStyle(palette.primary)
                Text(subtitle)
                    .foregroundStyle(palette.secondary)
            }
            .multilineTextAlignment(.center)

            // Only offer Touch ID when the Mac can do it right now (no sensor,
            // lid closed, nothing enrolled…). Otherwise the password button is
            // the only way in.
            if touchIDAvailable {
                VStack(spacing: 14) {
                    TouchIDTarget(reason: reason, onSuccess: onSuccess) { error in
                        withAnimation(.snappy) { failureMessage = Authentication.message(for: error) }
                    }
                    .id(attempt)

                    Text(caption)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(palette.primary)
                }
            }

            if let failureMessage {
                Text(failureMessage)
                    .font(.callout)
                    .foregroundStyle(palette.danger)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack(spacing: 10) {
                if touchIDAvailable {
                    if failureMessage != nil {
                        Button("Try Again") {
                            withAnimation(.snappy) { failureMessage = nil }
                            attempt += 1
                        }
                    }
                    Button("Use Password…", action: authenticateWithPassword)
                } else {
                    // Without Touch ID, the password is the main action.
                    Button("Unlock with Password…", action: authenticateWithPassword)
                        .buttonStyle(OliveButtonStyle())
                }
                extra
            }
            .buttonStyle(.borderless)
            .tint(palette.accent)
        }
        .onAppear { touchIDAvailable = Authentication.canUseTouchID() }
        .padding(36)
        .frame(maxWidth: 380)
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.rule, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    /// Falls back to the system prompt, which also accepts the login password.
    private func authenticateWithPassword() {
        Task {
            do {
                if try await Authentication.authenticateWithPassword(reason: reason) {
                    onSuccess()
                }
            } catch {
                withAnimation(.snappy) { failureMessage = Authentication.message(for: error) }
            }
        }
    }
}

extension AuthenticationPanel where Extra == EmptyView {
    init(title: LocalizedStringKey, subtitle: LocalizedStringKey, caption: LocalizedStringKey,
         reason: LocalizedStringResource, theme: AppTheme, onSuccess: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, caption: caption, reason: reason,
                  theme: theme, onSuccess: onSuccess) { EmptyView() }
    }
}

/// A compact Touch ID prompt that sits inside a form, e.g. to reveal a saved
/// password without leaving the page.
struct InlineTouchID: View {
    let reason: LocalizedStringResource
    let caption: LocalizedStringKey
    let palette: ThemePalette
    let onSuccess: () -> Void
    let onCancel: () -> Void

    @State private var attempt = 0
    @State private var failureMessage: String?
    @State private var touchIDAvailable = Authentication.canUseTouchID()

    var body: some View {
        HStack(spacing: 14) {
            if touchIDAvailable {
                TouchIDTarget(reason: reason, size: 56, onSuccess: onSuccess) { error in
                    withAnimation(.snappy) { failureMessage = Authentication.message(for: error) }
                }
                .id(attempt)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(touchIDAvailable ? caption : "Confirm with your Mac password")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(palette.primary)
                if let failureMessage {
                    Text(failureMessage)
                        .font(.caption)
                        .foregroundStyle(palette.danger)
                }
            }
            Spacer(minLength: 8)
            if failureMessage != nil && touchIDAvailable {
                Button("Try Again") {
                    withAnimation(.snappy) { failureMessage = nil }
                    attempt += 1
                }
            }
            Button(touchIDAvailable ? "Use Password…" : "Confirm…", action: authenticateWithPassword)
            Button("Cancel", action: onCancel)
        }
        .buttonStyle(.borderless)
        .tint(palette.accent)
        .onAppear { touchIDAvailable = Authentication.canUseTouchID() }
    }

    private func authenticateWithPassword() {
        Task {
            do {
                if try await Authentication.authenticateWithPassword(reason: reason) { onSuccess() }
            } catch {
                withAnimation(.snappy) { failureMessage = Authentication.message(for: error) }
            }
        }
    }
}
