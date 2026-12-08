import SwiftUI

// Settings: Account (local caregiver name + language), Household (iCloud sharing placeholder,
// tracking preferences, delete household), and Babies CRUD.

/// Settings home: local caregiver identity and the three areas.
struct SettingsHomeView: View {
    let session: AppSession

    var body: some View {
        GroupedList {
            Section { identity }
            Section {
                row(.settingsAccount, title: "Account", value: nil, id: "settingsAccountRow")
                row(.settingsHousehold, title: "Household", value: nil, id: "settingsHouseholdRow")
                row(.settingsBabies, title: "Babies", value: session.household.map { Text("\($0.babies.count) babies") }, id: "settingsBabiesRow")
            }
        }
        .navigationTitle(Text("Settings"))
        // Again on every return, so counts follow what the sub-screens changed.
        .onAppear { session.refreshHousehold() }
    }

    private var identity: some View {
        HStack(spacing: 14) {
            InitialAvatar(name: session.caregiverName, size: 48)
            Text(verbatim: session.caregiverName ?? "")
                .font(Theme.Fonts.body.weight(.bold))
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .accessibilityIdentifier("settingsIdentityName")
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

/// Local caregiver display name and UI language (`en`/`sv`), saved to `LocalProfileStore`.
struct AccountView: View {
    let session: AppSession

    @State private var name: String
    @State private var language: String
    @State private var saving = false
    @State private var error: FlowError?

    init(session: AppSession) {
        self.session = session
        _name = State(initialValue: session.caregiverName ?? "")
        _language = State(initialValue: session.language.code)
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

/// iCloud sharing placeholder, tracking preferences, and deleting the local household.
struct SettingsHouseholdView: View {
    let store: SettingsStore
    let format: TodayFormat

    @State private var confirmingDelete = false

    var body: some View {
        GroupedList {
            if let household = store.household {
                sharingPlaceholder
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
        .alert("Delete this household? This removes all babies and cannot be undone.", isPresented: $confirmingDelete) {
            Button("Delete household", role: .destructive) { Task { await store.delete() } }
                .accessibilityIdentifier("confirmDeleteHouseholdButton")
            Button("Cancel", role: .cancel) {}
        }
    }

    private var sharingPlaceholder: some View {
        Section("Sharing") {
            HStack(spacing: 12) {
                Image(systemName: "icloud")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.Colors.sage)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Household sharing via iCloud")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text("Coming next")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("icloudSharingPlaceholder")
        }
    }

    private var dangerZone: some View {
        Section {
            Button(role: .destructive) { confirmingDelete = true } label: {
                PendingLabel(title: "Delete household", pending: store.deleting, tint: Theme.Colors.danger)
            }
            .disabled(store.deleting)
            .accessibilityIdentifier("deleteHouseholdButton")
        } footer: {
            ErrorText(error: store.error)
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
