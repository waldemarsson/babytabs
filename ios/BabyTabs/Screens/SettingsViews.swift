import SwiftUI
import UIKit

// I8: Settings (PWA `routes/settings/**`, handoff Round 3). Each area is a screen pushed on Today's
// NavigationStack; confirmations are native alerts with the PWA's prompt copy (spec A1).

/// Settings home: who is signed in, and the three areas with live counts.
struct SettingsHomeView: View {
    let session: AppSession

    var body: some View {
        GroupedList {
            if let me = session.me {
                Section { identity(me) }
                Section {
                    row(.settingsAccount, title: "Account", value: nil, id: "settingsAccountRow")
                    row(.settingsHousehold, title: "Household", value: me.household.map { Text("\($0.memberCount) members") }, id: "settingsHouseholdRow")
                    row(.settingsBabies, title: "Babies", value: me.household.map { Text("\($0.babyCount) babies") }, id: "settingsBabiesRow")
                }
            }
        }
        .navigationTitle(Text("Settings"))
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
            .lineLimit(1)
        }
        .padding(.vertical, 4)
    }

    private func row(_ destination: TodayDestination, title: LocalizedStringKey, value: Text?, id: String) -> some View {
        NavigationLink(value: destination) {
            HStack {
                Text(title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                value?
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityIdentifier("\(id)Value")
            }
        }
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
            .font(.system(size: size * 0.38, weight: .bold))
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
        GroupedList {
            InitialAvatar(name: name, size: 64)
                .frame(maxWidth: .infinity)
                .clearRow()
            Section("Name") {
                TextField("Name", text: $name)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .accessibilityIdentifier("accountNameField")
            }
            Section("Email") {
                HStack {
                    Text(verbatim: session.me?.email ?? "")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(Theme.Colors.textSecondary)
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
            Section {
                Picker("Language", selection: $language) {
                    // Each language named in itself, like the PWA's picker.
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "Svenska").tag("sv")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("accountLanguagePicker")
            } header: {
                Text("Language")
            } footer: {
                ErrorText(error: error)
            }
            Section {
                Button(role: .destructive) {
                    signingOut = true
                    Task { await session.signOut() }
                } label: { PendingLabel(title: "Log out", pending: signingOut, tint: Theme.Colors.danger) }
                    .disabled(signingOut)
                    .accessibilityIdentifier("logOutButton")
            }
        }
        .navigationTitle(Text("Account"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) { PendingLabel(title: "Save", pending: saving, tint: Theme.Colors.sage) }
                    .disabled(OnboardingRules.trimmedName(name) == nil || saving)
                    .accessibilityIdentifier("saveAccountButton")
            }
        }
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
        GroupedList {
            if let household = store.household {
                Section("Members") {
                    ForEach(household.members, id: \.userId) { memberRow($0) }
                }
                invite(household)
                if let preferences = household.preferences {
                    TrackingSection(store: store, preferences: preferences)
                }
                dangerZone
            } else if let error = store.loadError {
                ErrorText(error: error).clearRow()
            } else {
                ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            }
        }
        .navigationTitle(Text("Household"))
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
                // Borderless: only the button takes the tap, not the whole row.
                .buttonStyle(.borderless)
                .font(Theme.Fonts.secondary.weight(.semibold))
                .foregroundStyle(Theme.Colors.danger)
                .disabled(store.removingUserId != nil)
                .accessibilityIdentifier("removeMemberButton-\(name)")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memberRow-\(name)")
    }

    private func invite(_ household: Household) -> some View {
        Section {
            Text(verbatim: household.inviteCode)
                .font(.title.weight(.heavy))
                .tracking(2)
                .foregroundStyle(Theme.Colors.sage)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityIdentifier("inviteCode")
            ShareLink(item: household.inviteCode, subject: Text("BabyTabs invite code")) {
                Label("Share code", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("shareCodeButton")
            Button { copy(household.inviteCode) } label: {
                Label(copied ? "Copied!" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .accessibilityIdentifier("copyCodeButton")
            Button { Task { await store.rotate() } } label: {
                HStack {
                    Label("Rotate code", systemImage: "arrow.triangle.2.circlepath")
                    if store.rotating {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(!store.isAdmin || store.rotating)
            .accessibilityIdentifier("rotateCodeButton")
        } header: {
            Text("Invite code")
        } footer: {
            ErrorText(error: store.error)
        }
    }

    private var dangerZone: some View {
        Section {
            Button(role: .destructive) { confirming = .leave } label: {
                PendingLabel(title: "Leave household", pending: store.leaving, tint: Theme.Colors.danger)
            }
            .disabled(store.isSoleMember || store.leaving)
            .accessibilityIdentifier("leaveHouseholdButton")
            Button(role: .destructive) { confirming = .delete } label: {
                PendingLabel(title: "Delete household", pending: store.deleting, tint: Theme.Colors.danger)
            }
            .disabled(!store.canDelete || store.deleting)
            .accessibilityIdentifier("deleteHouseholdButton")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if store.isSoleMember {
                    Text("You're the only member — delete the household instead of leaving.")
                        .accessibilityIdentifier("leaveHelper")
                }
                if !store.canDelete {
                    Text("Only available when you're the sole member")
                        .accessibilityIdentifier("deleteHelper")
                }
            }
        }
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
        Section {
            toggle("Sleep", \.trackSleep, id: "trackSleepToggle", image: EventKind.sleep.image, color: EventKind.sleep.tint)
            toggle("Feeds", \.trackFeed, id: "trackFeedToggle", image: EventKind.breastfeed.image, color: EventKind.breastfeed.tint)
            toggle("Diapers", \.trackDiaper, id: "trackDiaperToggle", image: EventKind.diaper.image, color: EventKind.diaper.tint)
            toggle("Vitamin D", \.trackVitaminD, id: "trackVitaminDToggle", image: EventKind.vitaminD.image, color: EventKind.vitaminD.tint)
            // Today's development line's symbol and accent.
            toggle("Development", \.trackDevelopment, id: "trackDevelopmentToggle", image: Image(systemName: "sparkles"), color: Theme.Colors.sage)
        } header: {
            Text("What we track")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Turn off what you don’t log. Anything already logged stays in the timeline.")
                Text("Hides the weekly note on Today and the development screen. Anything you have marked is kept.")
                if !preferences.trackSleep, !preferences.trackFeed, !preferences.trackDiaper, !preferences.trackVitaminD {
                    Text("Nothing is tracked — your home screen will just show the timeline.")
                        .accessibilityIdentifier("nothingTracked")
                }
            }
        }
        Section {
            // Disabled rather than hidden while vitamin D is off, so the dependency stays visible.
            toggle("Warn if the dose is late", \.vitaminDWarningEnabled, id: "vitaminDWarningToggle", color: EventKind.vitaminD.tint, enabled: preferences.trackVitaminD)
            Picker("Warn from", selection: binding(\.vitaminDWarningHour)) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(verbatim: String(format: "%02d:00", hour)).tag(hour)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.Colors.textSecondary)
            .disabled(store.savingPreferences || !preferences.trackVitaminD || !preferences.vitaminDWarningEnabled)
            .accessibilityIdentifier("vitaminDWarningHourPicker")
        } header: {
            Text("Vitamin D reminder")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !preferences.trackVitaminD {
                    Text("Turn vitamin D tracking on to use the reminder.")
                }
                if store.preferencesFailed {
                    Text("Could not save. Please try again.")
                        .foregroundStyle(Theme.Colors.danger)
                        .accessibilityIdentifier("preferencesError")
                }
            }
        }
    }

    private func toggle(_ label: LocalizedStringKey, _ keyPath: WritableKeyPath<HouseholdPreferences, Bool>, id: String, image: Image? = nil, color: Color, enabled: Bool = true) -> some View {
        Toggle(isOn: binding(keyPath)) {
            if let image {
                // Not a Label: a list Label drops the custom diaper symbol.
                HStack(spacing: 14) {
                    image
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(color)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    Text(label)
                }
            } else {
                Text(label)
            }
        }
        .tint(color)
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
