import BabyTabsCore
import SwiftUI

/// The PWA's `Button.svelte` variants and the pieces the screens share.

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    /// Sage by default; the log sheets use their kind's color, with the dark background as text.
    var tint: Color?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(tint == nil ? palette.onSage : palette.bg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(tint ?? palette.sage, in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

/// `text` (sage) and `text-muted` (tertiary) link-style actions.
struct TextActionStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    var muted = false
    /// `palette.sage` when nil.
    var tint: Color?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(muted ? Theme.Fonts.secondary : Theme.Fonts.secondary.weight(.semibold))
            .foregroundStyle(muted ? palette.textTertiary : tint ?? palette.sage)
            .multilineTextAlignment(.center)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.5)
    }
}

/// A button label that swaps to a spinner while its action runs, keeping its size.
struct PendingLabel: View {
    let title: LocalizedStringKey
    let pending: Bool
    /// `palette.onSage` when nil.
    var tint: Color?
    @Environment(\.palette) private var palette

    var body: some View {
        Text(title)
            .opacity(pending ? 0 : 1)
            .overlay { if pending { ProgressView().tint(tint ?? palette.onSage) } }
    }
}

struct ScreenHeader: View {
    let title: LocalizedStringKey
    var subtitle: Text?
    var centered = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 6) {
            Text(title)
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            subtitle?
                .font(Theme.Fonts.secondary)
                .foregroundStyle(palette.textSecondary)
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}

/// B′'s grouped list in D's tokens: inset sections on the dark background, rows on `surface`.
/// A row or section sets its own `listRowBackground` to override.
struct GroupedList<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.palette) private var palette

    var body: some View {
        List {
            content.listRowBackground(palette.surface)
        }
        .listStyle(.insetGrouped)
        .listRowSeparatorTint(palette.divider)
        .scrollContentBackground(.hidden)
        .background(palette.bg)
        .foregroundStyle(palette.textPrimary, palette.textSecondary, palette.textTertiary)
        .tint(palette.sage)
        .scrollDismissesKeyboard(.interactively)
    }
}

/// The top of an edit sheet: the length in large type under what it is or when it was.
struct SummaryRow: View {
    let caption: String?
    let value: String
    var detail: String?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let caption {
                Text(verbatim: caption).font(Theme.Fonts.secondary).foregroundStyle(palette.textSecondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: value).font(Theme.Fonts.timer).foregroundStyle(palette.textPrimary)
                Spacer(minLength: 8)
                if let detail {
                    Text(verbatim: detail).font(Theme.Fonts.secondary).foregroundStyle(palette.textSecondary)
                }
            }
            .monospacedDigit()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The failure an action threw, in `danger`; nothing for errors the router already handled.
struct ErrorText: View {
    let error: FlowError?
    var centered = false
    @Environment(\.palette) private var palette

    var body: some View {
        if let message = error?.message {
            Text(message)
                .font(Theme.Fonts.secondary)
                .foregroundStyle(palette.danger)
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

    /// `.navigationTitle` on a bar that follows the palette. In Ultra-Dim the bar is black and the title
    /// is drawn inline in amber: UIKit draws navigation titles white and SwiftUI has no title color.
    /// A `subtitle` goes under an inline title.
    func paletteNavigationTitle(_ title: Text, subtitle: Text? = nil, inline: Bool = false) -> some View {
        modifier(PaletteNavigationTitle(title: title, subtitle: subtitle, inline: inline))
    }

    /// Every time picker's zone and clock: the app's zone, on 24 hours, in the app's language.
    func appTimePicker() -> some View {
        modifier(AppTimePicker())
    }

    /// A text field on its own `surface` field, in the log sheets.
    func fieldBackground() -> some View {
        modifier(FieldBackground())
    }
}

private struct FieldBackground: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .font(Theme.Fonts.body)
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.field))
    }
}

private struct AppTimePicker: ViewModifier {
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        content
            .environment(\.timeZone, AppTimeZone.current)
            .environment(\.locale, LanguageSetting.pickerLocale(locale))
    }
}

private struct PaletteNavigationTitle: ViewModifier {
    let title: Text
    let subtitle: Text?
    let inline: Bool
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(inline || palette.isDim ? .inline : .automatic)
            .toolbarBackground(palette.bg, for: .navigationBar)
            .toolbarBackgroundVisibility(palette.isDim ? .visible : .automatic, for: .navigationBar)
            .toolbar {
                if palette.isDim || subtitle != nil {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            title.font(.headline).foregroundStyle(palette.textPrimary).accessibilityHidden(true)
                            subtitle?.font(Theme.Fonts.caption).foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            }
    }
}
