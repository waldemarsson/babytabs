import SwiftUI

/// The PWA's `routes/login`: email → emailed six-digit code → session.
struct SignInView: View {
    let session: AppSession

    private enum Step { case email, code }
    /// Which action is in flight: every control is disabled, only its button spins.
    private enum Pending { case request, verify, resend }

    @State private var step = Step.email
    @State private var email = ""
    @State private var code = ""
    @State private var pending: Pending?
    @State private var error: FlowError?
    @State private var resent = false

    var body: some View {
        GroupedList {
            switch step {
            case .email: emailStep
            case .code: codeStep
            }
        }
        .contentMargins(.top, 48, for: .scrollContent)
        .disabled(pending != nil)
    }

    @ViewBuilder private var emailStep: some View {
        VStack(spacing: 20) {
            Image("AppMark")
                .resizable()
                .frame(width: 72, height: 72)
                .clipShape(.rect(cornerRadius: 16))
                .accessibilityLabel(Text("BabyTabs icon"))
            ScreenHeader(title: "Sign in to BabyTabs", subtitle: Text("We'll email you a code — no password needed."), centered: true)
        }
        .padding(.bottom, 8)
        .clearRow()
        Section("Email") {
            TextField("Email", text: $email, prompt: Text("you@email.com").foregroundStyle(Theme.Colors.textTertiary))
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.send)
                .onSubmit(requestCode)
                .accessibilityIdentifier("emailField")
        }
        VStack(spacing: 14) {
            Button(action: requestCode) { PendingLabel(title: "Send code", pending: pending == .request) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(trimmedEmail.isEmpty)
                .accessibilityIdentifier("sendCodeButton")
            ErrorText(error: error, centered: true)
        }
        .clearRow()
    }

    @ViewBuilder private var codeStep: some View {
        VStack(spacing: 20) {
            Image(systemName: "envelope")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Theme.Colors.sage)
                .frame(width: 72, height: 72)
                .background(Theme.Colors.surface, in: .rect(cornerRadius: 24))
                .accessibilityHidden(true)
            ScreenHeader(
                title: "Check your email",
                subtitle: Text("We sent a 6-digit code to \(Text(verbatim: trimmedEmail).foregroundStyle(Theme.Colors.textPrimary)). Enter it below to sign in."),
                centered: true
            )
        }
        .padding(.bottom, 8)
        .clearRow()
        Section("Code") {
            TextField("Code", text: $code, prompt: Text(verbatim: "000000").foregroundStyle(Theme.Colors.textTertiary))
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .onChange(of: code) { _, new in
                    let normalized = OnboardingRules.normalizeLoginCode(new)
                    if normalized != new { code = normalized }
                }
                .accessibilityIdentifier("codeField")
        }
        // One button per row: a list row with several buttons sends a tap to all of them.
        VStack(spacing: 14) {
            Button(action: verify) { PendingLabel(title: "Sign in", pending: pending == .verify) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!OnboardingRules.isCompleteLoginCode(code))
                .accessibilityIdentifier("signInButton")
            ErrorText(error: error, centered: true)
            if resent {
                Text("New code sent. The previous one no longer works.")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("noticeMessage")
            }
        }
        .clearRow()
        Button(action: resend) { Text("Send a new code") }
            .buttonStyle(TextActionStyle())
            .frame(maxWidth: .infinity)
            .clearRow()
            .accessibilityIdentifier("resendButton")
        Button(action: useDifferentEmail) { Text("Use a different email") }
            .buttonStyle(TextActionStyle(muted: true))
            .frame(maxWidth: .infinity)
            .clearRow()
            .accessibilityIdentifier("differentEmailButton")
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func requestCode() {
        guard !trimmedEmail.isEmpty, pending == nil else { return }
        run(.request) {
            try await session.requestCode(email: email)
            // Stay on the email step when this fails: no code exists to type.
            step = .code
        }
    }

    private func verify() {
        guard OnboardingRules.isCompleteLoginCode(code), pending == nil else { return }
        run(.verify) { try await session.verify(email: email, code: code) }
    }

    private func resend() {
        run(.resend) {
            try await session.requestCode(email: email)
            // Issuing invalidates the previous code; say so, or the user types the old one.
            code = ""
            resent = true
        }
    }

    private func useDifferentEmail() {
        email = ""
        code = ""
        error = nil
        resent = false
        step = .email
    }

    /// `work` throws only `FlowError`s (the session's actions); closures can't declare that yet.
    private func run(_ action: Pending, _ work: @escaping () async throws -> Void) {
        pending = action
        error = nil
        resent = false
        Task {
            do {
                try await work()
            } catch {
                self.error = error as? FlowError ?? .failed(status: nil)
            }
            pending = nil
        }
    }
}
