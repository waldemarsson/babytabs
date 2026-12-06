import SwiftUI

/// The PWA's `Button.svelte` variants and form pieces shared by the sign-in and onboarding screens.

struct PrimaryButtonStyle: ButtonStyle {
    /// Sage by default; the log sheets use their kind's color, with the dark background as text.
    var tint: Color?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(tint == nil ? Theme.Colors.sageTextOn : Theme.Colors.bg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(tint ?? Theme.Colors.sage, in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

/// `text` (sage) and `text-muted` (tertiary) link-style actions.
struct TextActionStyle: ButtonStyle {
    var muted = false
    var tint = Theme.Colors.sage
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(muted ? Theme.Fonts.secondary : Theme.Fonts.secondary.weight(.semibold))
            .foregroundStyle(muted ? Theme.Colors.textTertiary : tint)
            .multilineTextAlignment(.center)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.5)
    }
}

/// Full-width outlined danger button (Log out, the Settings danger zone).
struct DangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(Theme.Colors.danger)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.Colors.dangerBg, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.Colors.dangerBorder, lineWidth: 1.5))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}

/// A button label that swaps to a spinner while its action runs, keeping its size.
struct PendingLabel: View {
    let title: LocalizedStringKey
    let pending: Bool
    var tint = Theme.Colors.sageTextOn

    var body: some View {
        Text(title)
            .opacity(pending ? 0 : 1)
            .overlay { if pending { ProgressView().tint(tint) } }
    }
}

struct ScreenHeader: View {
    let title: LocalizedStringKey
    var subtitle: Text?
    var centered = false

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 6) {
            Text(title)
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            subtitle?
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}

/// A labelled input on the handoff's `surface` rounded-16 field.
struct FormField<Content: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(Theme.Fonts.micro)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Colors.textTertiary)
            content
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textPrimary)
                .tint(Theme.Colors.sage)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.field))
        }
    }
}

/// The failure an action threw, in `danger`; nothing for errors the router already handled.
struct ErrorText: View {
    let error: FlowError?
    var centered = false

    var body: some View {
        if let message = error?.message {
            Text(message)
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.danger)
                .multilineTextAlignment(centered ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                .accessibilityIdentifier("errorMessage")
        }
    }
}

extension View {
    /// The onboarding screens' frame: dark background, the handoff's horizontal padding.
    func screenLayout() -> some View {
        padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.Colors.bg)
    }
}
