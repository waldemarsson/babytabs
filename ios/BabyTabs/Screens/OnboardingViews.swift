import SwiftUI

/// The PWA's `routes/onboarding/+page.svelte`, plus a language picker (spec D1): switching it changes
/// the UI at once, and Continue saves both fields.
struct NameView: View {
    let session: AppSession
    @Bindable var language: LanguageSetting

    @State private var name = ""
    @State private var saving = false
    @State private var error: FlowError?

    var body: some View {
        GroupedList {
            ScreenHeader(title: "What should we call you?", subtitle: Text("This appears next to things you log, so your partner knows who did what."))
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
            ErrorText(error: error).clearRow()
        }
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                Button(action: save) { PendingLabel(title: "Continue", pending: saving) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(OnboardingRules.trimmedName(name) == nil)
                    .accessibilityIdentifier("continueButton")
            }
        }
        .disabled(saving)
    }

    private func save() {
        guard let trimmed = OnboardingRules.trimmedName(name), !saving else { return }
        saving = true
        error = nil
        Task {
            do throws(FlowError) {
                try await session.saveProfile(name: trimmed, language: language.code)
            } catch {
                self.error = error
            }
            saving = false
        }
    }
}

/// `routes/onboarding/household`: create a household or go to the join screen.
struct HouseholdView: View {
    let session: AppSession

    @State private var creating = false
    @State private var error: FlowError?

    var body: some View {
        GroupedList {
            ScreenHeader(title: "Set up your household", subtitle: Text("A household shares one baby timeline between caregivers."))
                .padding(.top, 12)
                .clearRow()
            Section {
                OptionRow(
                    symbol: "plus", tint: Theme.Colors.sage,
                    title: "Create a new household", subtitle: "Start tracking for your baby", pending: creating, action: create
                )
                .accessibilityIdentifier("createHouseholdButton")
                OptionRow(
                    symbol: "person.2", tint: Theme.Colors.peach,
                    title: "Join with an invite code", subtitle: "Enter a code from your partner", pending: false, action: session.showJoin
                )
                .accessibilityIdentifier("joinHouseholdButton")
            }
            ErrorText(error: error).clearRow()
        }
        .disabled(creating)
    }

    private func create() {
        creating = true
        error = nil
        Task {
            do throws(FlowError) {
                try await session.createHousehold()
            } catch {
                self.error = error
            }
            creating = false
        }
    }
}

/// One row of the household choice: tinted icon circle, title, subtitle, chevron.
private struct OptionRow: View {
    let symbol: String
    let tint: Color
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let pending: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.18), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(subtitle)
                        .font(Theme.Fonts.secondary)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if pending {
                    ProgressView().tint(Theme.Colors.textTertiary)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A single call to action pinned above the keyboard or the bottom edge.
struct BottomAction<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background(Theme.Colors.bg)
    }
}

/// `routes/onboarding/join`: eight character boxes shown `XXXX-XXXX`. One hidden text field takes
/// typing and paste, so a pasted `abcd-efgh` fills every box at once.
struct JoinView: View {
    let session: AppSession

    @State private var characters = ""
    @State private var joining = false
    @State private var error: FlowError?
    @FocusState private var focused: Bool

    var body: some View {
        GroupedList {
            VStack(alignment: .leading, spacing: 8) {
                Button(action: session.showHousehold) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: 44, height: 44, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Back"))
                .accessibilityIdentifier("backButton")
                ScreenHeader(title: "Join your household", subtitle: Text("Enter the code your partner shared with you."))
            }
            .clearRow()
            Section("Invite code") {
                boxes.padding(.vertical, 6)
            }
            ErrorText(error: error).clearRow()
        }
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                Button(action: join) { PendingLabel(title: "Join household", pending: joining) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(OnboardingRules.formattedInviteCode(characters) == nil)
                    .accessibilityIdentifier("joinButton")
            }
        }
        .disabled(joining)
        .onAppear { focused = true }
    }

    private var boxes: some View {
        HStack(spacing: 8) {
            ForEach(0..<OnboardingRules.inviteCodeLength, id: \.self) { index in
                if index == 4 {
                    Text(verbatim: "-")
                        .font(Theme.Fonts.body.weight(.bold))
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                box(index)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
        .overlay {
            TextField("Invite code", text: $characters)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .focused($focused)
                .foregroundStyle(.clear)
                .tint(.clear)
                .onChange(of: characters) { _, new in
                    let normalized = OnboardingRules.normalizeInviteCode(new)
                    if normalized != new { characters = normalized }
                }
                .submitLabel(.join)
                .onSubmit(join)
                .accessibilityIdentifier("inviteCodeField")
        }
    }

    private func box(_ index: Int) -> some View {
        let chars = Array(characters)
        let isCursor = focused && index == min(chars.count, OnboardingRules.inviteCodeLength - 1)
        return Text(verbatim: index < chars.count ? String(chars[index]) : "")
            .font(.body.weight(.bold))
            .foregroundStyle(Theme.Colors.textPrimary)
            .frame(width: 32, height: 44)
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isCursor ? Theme.Colors.sage : .clear, lineWidth: 1.5))
    }

    private func join() {
        guard let code = OnboardingRules.formattedInviteCode(characters), !joining else { return }
        joining = true
        error = nil
        Task {
            do throws(FlowError) {
                try await session.join(code: code)
            } catch {
                self.error = error
            }
            joining = false
        }
    }
}
