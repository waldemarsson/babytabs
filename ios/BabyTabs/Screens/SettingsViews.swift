import SwiftUI
import UIKit

// I8: Settings (PWA `routes/settings/**`, handoff Round 3). Each area is a screen pushed on Today's
// NavigationStack; confirmations are native alerts with the PWA's prompt copy (spec A1).

/// Settings home: who is signed in, and the three areas with live counts.
struct SettingsHomeView: View {
    let session: AppSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "Settings")
                if let me = session.me {
                    identity(me)
                    VStack(spacing: 0) {
                        row(.settingsAccount, title: "Account", value: nil, id: "settingsAccountRow")
                        Divider().overlay(Theme.Colors.divider)
                        row(.settingsHousehold, title: "Household", value: me.household.map { Text("\($0.memberCount) members") }, id: "settingsHouseholdRow")
                        Divider().overlay(Theme.Colors.divider)
                        row(.settingsBabies, title: "Babies", value: me.household.map { Text("\($0.babyCount) babies") }, id: "settingsBabiesRow")
                    }
                    .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
                }
            }
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .background(Theme.Colors.bg)
        // Again on every return, so the counts follow what the sub-screens changed.
        .onAppear { Task { try? await session.reroute() } }
    }

    private func identity(_ me: Me) -> some View {
        HStack(spacing: 14) {
            InitialAvatar(name: me.name ?? me.email, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: me.name ?? me.email)
                    .font(Theme.Fonts.body.weight(.bold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityIdentifier("settingsIdentityName")
                if me.name != nil {
                    Text(verbatim: me.email)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityIdentifier("settingsIdentityEmail")
                }
            }
        }
    }

    private func row(_ destination: TodayDestination, title: LocalizedStringKey, value: Text?, id: String) -> some View {
        NavigationLink(value: destination) {
            HStack {
                Text(title)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                value?
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityIdentifier("\(id)Value")
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// A round avatar with the name's initial; `?` without one (PWA `Avatar.svelte`).
struct InitialAvatar: View {
    let name: String?
    var size: CGFloat = 40
    var color: Color?

    var body: some View {
        Text(verbatim: name?.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?")
            .font(.custom(Theme.fontFamily, size: size * 0.38, relativeTo: .body).weight(.bold))
            .foregroundStyle(color == nil ? Theme.Colors.textSecondary : Theme.Colors.bg)
            .frame(width: size, height: size)
            .background(color ?? Theme.Colors.surfaceAlt, in: .circle)
            .accessibilityHidden(true)
    }
}

// MARK: Account

/// Name and language, saved together (`PATCH /auth/me`); the app switches language from the
/// response. Log out keeps the `logOutButton` id the older UI tests use.
struct AccountView: View {
    let session: AppSession

    @State private var name: String
    @State private var language: String
    @State private var saving = false
    @State private var signingOut = false
    @State private var error: FlowError?

    init(session: AppSession) {
        self.session = session
        _name = State(initialValue: session.me?.name ?? "")
        _language = State(initialValue: session.me?.language ?? "en")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "Account")
                InitialAvatar(name: name, size: 56)
                FormField(label: "Name") {
                    TextField("Name", text: $name)
                        .textContentType(.givenName)
                        .submitLabel(.done)
                        .accessibilityIdentifier("accountNameField")
                }
                FormField(label: "Email") {
                    HStack {
                        Text(verbatim: session.me?.email ?? "")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .accessibilityIdentifier("accountEmail")
                        Spacer()
                        Text("Verified")
                            .font(Theme.Fonts.micro)
                            .foregroundStyle(Theme.Colors.sage)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.Colors.sageTintBg, in: .capsule)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Language")
                        .font(Theme.Fonts.micro)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.Colors.textTertiary)
                    Picker("Language", selection: $language) {
                        // Each language named in itself, like the PWA's picker.
                        Text(verbatim: "English").tag("en")
                        Text(verbatim: "Svenska").tag("sv")
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("accountLanguagePicker")
                }
                ErrorText(error: error)
                Button(action: save) { PendingLabel(title: "Save changes", pending: saving) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(OnboardingRules.trimmedName(name) == nil || saving)
                    .padding(.top, 8)
                    .accessibilityIdentifier("saveAccountButton")
                Button {
                    signingOut = true
                    Task { await session.signOut() }
                } label: { PendingLabel(title: "Log out", pending: signingOut) }
                    .buttonStyle(DangerButtonStyle())
                    .disabled(signingOut)
                    .padding(.top, 24)
                    .accessibilityIdentifier("logOutButton")
            }
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .background(Theme.Colors.bg)
        .scrollDismissesKeyboard(.interactively)
    }

    private func save() {
        guard let trimmed = OnboardingRules.trimmedName(name), !saving else { return }
        saving = true
        error = nil
        Task {
            do throws(FlowError) {
                try await session.updateAccount(name: trimmed, language: language)
                name = trimmed
            } catch {
                self.error = error
            }
            saving = false
        }
    }
}

// MARK: Household

/// Members, invite code, tracking preferences and the danger zone (PWA
/// `routes/settings/household/+page.svelte`). Tracking is open to every member (spec A2).
struct SettingsHouseholdView: View {
    let store: SettingsStore
    let format: TodayFormat

    private enum Confirm: Identifiable {
        case remove(HouseholdMember), leave, delete
        var id: String {
            switch self {
            case .remove(let member): member.userId.uuidString
            case .leave: "leave"
            case .delete: "delete"
            }
        }
    }

    @State private var confirming: Confirm?
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "Household")
                if let household = store.household {
                    members(household)
                    invite(household)
                    ErrorText(error: store.error)
                    if let preferences = household.preferences {
                        TrackingSection(store: store, preferences: preferences)
                    }
                    dangerZone
                } else if let error = store.loadError {
                    ErrorText(error: error)
                } else {
                    ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .background(Theme.Colors.bg)
        .onAppear { Task { await store.load() } }
        .alert(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), presenting: confirming) { target in
            switch target {
            case .remove(let member):
                Button("Remove", role: .destructive) { Task { await store.remove(member.userId) } }
                    .accessibilityIdentifier("confirmRemoveMemberButton")
            case .leave:
                Button("Leave household", role: .destructive) { Task { await store.leave() } }
                    .accessibilityIdentifier("confirmLeaveButton")
            case .delete:
                Button("Delete household", role: .destructive) { Task { await store.delete() } }
                    .accessibilityIdentifier("confirmDeleteHouseholdButton")
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var confirmTitle: Text {
        switch confirming {
        case .remove(let member): Text("Remove \(Self.displayName(member)) from this household?")
        case .leave: Text("Leave this household?")
        case .delete, nil: Text("Delete this household? This removes all babies and cannot be undone.")
        }
    }

    /// The PWA shows the user id for a member who hasn't picked a name yet.
    private static func displayName(_ member: HouseholdMember) -> String {
        member.name ?? member.userId.uuidString.lowercased()
    }

    private func members(_ household: Household) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(household.members.enumerated()), id: \.element.userId) { index, member in
                if index > 0 { Divider().overlay(Theme.Colors.divider) }
                memberRow(member)
            }
        }
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func memberRow(_ member: HouseholdMember) -> some View {
        let name = Self.displayName(member)
        return HStack(spacing: 12) {
            InitialAvatar(name: member.name)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: name)
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                    if member.userId == store.session.me?.id {
                        Text("(you)")
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .accessibilityIdentifier("youTag")
                    }
                }
                Text(verbatim: format.joined(member.joinedAt))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer(minLength: 8)
            if member.isAdmin {
                Text("Admin")
                    .font(Theme.Fonts.micro)
                    .foregroundStyle(Theme.Colors.sage)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.Colors.sageTintBg, in: .capsule)
                    .accessibilityIdentifier("adminPill")
            } else if store.isAdmin {
                Button { confirming = .remove(member) } label: {
                    if store.removingUserId == member.userId {
                        ProgressView().tint(Theme.Colors.danger)
                    } else {
                        Text("Remove")
                    }
                }
                .font(Theme.Fonts.secondary.weight(.semibold))
                .foregroundStyle(Theme.Colors.danger)
                .disabled(store.removingUserId != nil)
                .accessibilityIdentifier("removeMemberButton-\(name)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memberRow-\(name)")
    }

    private func invite(_ household: Household) -> some View {
        VStack(spacing: 12) {
            Text("Invite code")
                .font(Theme.Fonts.micro)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Colors.textTertiary)
            Text(verbatim: household.inviteCode)
                .font(.custom(Theme.fontFamily, size: 26, relativeTo: .title).weight(.heavy))
                .tracking(2)
                .foregroundStyle(Theme.Colors.sage)
                .accessibilityIdentifier("inviteCode")
            ShareLink(item: household.inviteCode, subject: Text("BabyTabs invite code")) { Text("Share code") }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("shareCodeButton")
            HStack(spacing: 24) {
                Button { copy(household.inviteCode) } label: { Text(copied ? "Copied!" : "Copy code") }
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("copyCodeButton")
                Button { Task { await store.rotate() } } label: {
                    Text("Rotate code").opacity(store.rotating ? 0 : 1)
                        .overlay { if store.rotating { ProgressView().tint(Theme.Colors.sage) } }
                }
                .buttonStyle(TextActionStyle())
                .disabled(!store.isAdmin || store.rotating)
                .accessibilityIdentifier("rotateCodeButton")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private var dangerZone: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { confirming = .leave } label: { PendingLabel(title: "Leave household", pending: store.leaving) }
                .buttonStyle(DangerButtonStyle())
                .disabled(store.isSoleMember || store.leaving)
                .accessibilityIdentifier("leaveHouseholdButton")
            if store.isSoleMember {
                helper("You're the only member — delete the household instead of leaving.", id: "leaveHelper")
            }
            Button { confirming = .delete } label: { PendingLabel(title: "Delete household", pending: store.deleting) }
                .buttonStyle(DangerButtonStyle())
                .disabled(!store.canDelete || store.deleting)
                .padding(.top, 6)
                .accessibilityIdentifier("deleteHouseholdButton")
            if !store.canDelete {
                helper("Only available when you're the sole member", id: "deleteHelper")
            }
        }
        .padding(.top, 12)
    }

    private func helper(_ text: LocalizedStringKey, id: String) -> some View {
        Text(text)
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(id)
    }

    private func copy(_ code: String) {
        UIPasteboard.general.string = code
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

/// "What we track" and the vitamin D reminder. Edits are optimistic and every control is disabled
/// while a save is in flight, so a tap can't race the one before it.
private struct TrackingSection: View {
    let store: SettingsStore
    let preferences: HouseholdPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What we track")
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Turn off what you don’t log. Anything already logged stays in the timeline.")
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
            card {
                toggle("Sleep", \.trackSleep, id: "trackSleepToggle")
                toggle("Feeds", \.trackFeed, id: "trackFeedToggle")
                toggle("Diapers", \.trackDiaper, id: "trackDiaperToggle")
                toggle("Vitamin D", \.trackVitaminD, id: "trackVitaminDToggle")
                toggle(
                    "Development", \.trackDevelopment, id: "trackDevelopmentToggle",
                    hint: "Hides the weekly note on Today and the development screen. Anything you have marked is kept."
                )
            }
            if !preferences.trackSleep, !preferences.trackFeed, !preferences.trackDiaper, !preferences.trackVitaminD {
                Text("Nothing is tracked — your home screen will just show the timeline.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityIdentifier("nothingTracked")
            }
            Text("Vitamin D reminder")
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            card {
                // Disabled rather than hidden while vitamin D is off, so the dependency stays visible.
                toggle(
                    "Warn if the dose is late", \.vitaminDWarningEnabled, id: "vitaminDWarningToggle",
                    hint: preferences.trackVitaminD ? nil : "Turn vitamin D tracking on to use the reminder.",
                    enabled: preferences.trackVitaminD
                )
                HStack {
                    Text("Warn from")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Spacer()
                    Picker("Warn from", selection: binding(\.vitaminDWarningHour)) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(verbatim: String(format: "%02d:00", hour)).tag(hour)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(Theme.Colors.sage)
                    .accessibilityIdentifier("vitaminDWarningHourPicker")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .disabled(store.savingPreferences || !preferences.trackVitaminD || !preferences.vitaminDWarningEnabled)
            }
            if store.preferencesFailed {
                Text("Could not save. Please try again.")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.danger)
                    .accessibilityIdentifier("preferencesError")
            }
        }
        .padding(.top, 8)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Group(subviews: content()) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().overlay(Theme.Colors.divider) }
                    row
                }
            }
        }
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func toggle(_ label: LocalizedStringKey, _ keyPath: WritableKeyPath<HouseholdPreferences, Bool>, id: String, hint: LocalizedStringKey? = nil, enabled: Bool = true) -> some View {
        Toggle(isOn: binding(keyPath)) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let hint {
                    Text(hint)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
        }
        .tint(Theme.Colors.sage)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .disabled(store.savingPreferences || !enabled)
        .accessibilityIdentifier(id)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<HouseholdPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { preferences[keyPath: keyPath] },
            set: { value in
                var next = preferences
                next[keyPath: keyPath] = value
                Task { await store.setPreferences(next) }
            }
        )
    }
}
