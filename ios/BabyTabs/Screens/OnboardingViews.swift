import BabyTabsCore
import SwiftUI

/// Caregiver display name and language step; switching language changes the UI at once, and
/// Continue saves both on this iPhone.
struct NameView: View {
    let session: AppSession
    @Bindable var language: LanguageSetting

    @State private var name = ""

    /// An invite opened before setup, whether or not its household is here yet (SWF-198).
    private var isJoining: Bool { session.sync?.join == .joining || session.isSharedHousehold }

    var body: some View {
        GroupedList {
            ScreenHeader(
                title: "What should we call you?",
                subtitle: isJoining
                    ? Text("You're joining a household. Enter your name to continue.")
                    : Text("Your name shows next to what you log, so your partner knows who did what.")
            )
            .padding(.top, 12)
            .clearRow()
            Section("First name") {
                TextField("First name", text: $name)
                    .textContentType(.givenName)
                    .submitLabel(.continue)
                    .onSubmit(save)
                    .accessibilityIdentifier("nameField")
            }
            Section("Language") {
                Picker("Language", selection: Binding(get: { language.code }, set: language.setLanguage)) {
                    // Each language named in itself, like the PWA's picker.
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "Svenska").tag("sv")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("languagePicker")
            }
        }
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                Button(action: save) { Text("Continue") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(OnboardingRules.trimmedName(name) == nil)
                    .accessibilityIdentifier("continueButton")
            }
        }
    }

    private func save() {
        guard let trimmed = OnboardingRules.trimmedName(name) else { return }
        session.saveProfile(name: trimmed, language: language.code)
    }
}

/// A single call to action pinned above the keyboard or the bottom edge.
struct BottomAction<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.palette) private var palette

    var body: some View {
        content
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background(palette.bg)
    }
}
