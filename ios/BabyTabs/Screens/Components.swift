import SwiftUI

/// The PWA's `Button.svelte` variants and the pieces the screens share.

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

/// PWA `OfflineBanner.svelte`: the device has no network, so timers can't start or stop.
struct OfflineBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 14))
                .foregroundStyle(Theme.Colors.danger)
                .accessibilityHidden(true)
            Text("You're offline. Reconnect to start or stop timers.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.offlineText)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.Colors.danger.opacity(0.14), in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.Colors.danger.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("offlineBanner")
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

/// B′'s grouped list in D's tokens: inset sections on the dark background, rows on `surface`.
/// A row or section sets its own `listRowBackground` to override.
struct GroupedList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        List {
            content.listRowBackground(Theme.Colors.surface)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.bg)
        .scrollDismissesKeyboard(.interactively)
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
    /// A list row without a card: a title, a call to action or a picture between the sections.
    /// Inset like the section headers; `edgeToEdge` spans the cards' width, for buttons and grids
    /// only: text there loses the first letter of each line to the row's clipping.
    func clearRow(edgeToEdge: Bool = false) -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: edgeToEdge ? 0 : 20, bottom: 0, trailing: edgeToEdge ? 0 : 20))
            .listRowSeparator(.hidden)
    }

    /// A text field on its own `surface` field, in the log sheets.
    func fieldBackground() -> some View {
        font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.field))
    }

    /// The onboarding screens' frame: dark background, the handoff's horizontal padding.
    func screenLayout() -> some View {
        padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.Colors.bg)
    }
}
