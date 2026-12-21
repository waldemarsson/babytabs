import BabyTabsCore
import SwiftUI

// Settings: Account (local caregiver name + language), Household (iCloud sync and sharing,
// tracking preferences, delete or leave household), and Babies CRUD.

/// Settings home: local caregiver identity and the three areas.
struct SettingsHomeView: View {
    @Environment(\.palette) private var palette
    let session: AppSession

    var body: some View {
        GroupedList {
            Section { identity }
            Section {
                row(.settingsAccount, title: "Account", value: nil, id: "settingsAccountRow")
                row(.settingsHousehold, title: "Household", value: nil, id: "settingsHouseholdRow")
                row(
                    .settingsBabies, title: "Babies",
                    value: session.household.map { Text("\($0.babies.count) babies") }, id: "settingsBabiesRow")
            }
            RemindersSection(session: session)
            NightModeSection(profile: session.profile, baby: session.selectedBaby)
        }
        .paletteNavigationTitle(Text("Settings"))
        // Again on every return, so counts follow what the sub-screens changed.
        .onAppear { session.refreshHousehold() }
    }

    private var identity: some View {
        HStack(spacing: 14) {
            InitialAvatar(name: session.caregiverName, size: 48)
            Text(verbatim: session.caregiverName ?? "")
                .font(Theme.Fonts.body.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .accessibilityIdentifier("settingsIdentityName")
        }
        .padding(.vertical, 4)
    }

    private func row(_ destination: TodayDestination, title: LocalizedStringKey, value: Text?, id: String) -> some View
    {
        NavigationLink(value: destination) {
            HStack {
                Text(title)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                value?
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("\(id)Value")
            }
        }
        .accessibilityIdentifier(id)
    }
}

/// Ultra-Dim Night Mode (SWF-68): on now, or on a schedule that follows the selected baby's night window
/// unless this iPhone sets its own times (SWF-114); and which zone times use (SWF-71). Stored on this iPhone.
private struct NightModeSection: View {
    @Environment(\.palette) private var palette
    let profile: LocalProfileStore
    let baby: Baby?
    @Environment(\.locale) private var locale

    /// Gregorian in the app's zone (Stockholm, or the device's with "Follow device timezone"), read
    /// fresh so a switch applies without relaunch.
    private static var appCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        return calendar
    }

    var body: some View {
        let settings = profile.nightMode
        Section {
            Toggle(isOn: binding(\.manual)) {
                HStack(spacing: 14) {
                    icon("moon.haze")
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Ultra-Dim Night Mode")
                        Text("Black screen, warm amber text")
                            .font(Theme.Fonts.meta)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }
            .tint(UltraDim.amber)
            .accessibilityIdentifier("nightModeToggle")
            Toggle(isOn: binding(\.scheduled)) {
                HStack(spacing: 14) {
                    icon("clock")
                    Text("On a schedule")
                }
            }
            .tint(UltraDim.amber)
            .accessibilityIdentifier("nightModeScheduleToggle")
            if settings.scheduled {
                Toggle("Own times on this iPhone", isOn: binding(\.usesCustomSchedule))
                    .tint(UltraDim.amber)
                    .accessibilityIdentifier("nightModeCustomToggle")
                if settings.usesCustomSchedule {
                    timeRow("From", \.fromMinute, id: "nightModeFrom")
                    timeRow("To", \.toMinute, id: "nightModeTo")
                } else {
                    followedWindow
                }
            }
            Toggle(
                isOn: Binding(
                    get: { profile.followsDeviceTimeZone }, set: { profile.setFollowsDeviceTimeZone($0) })
            ) {
                HStack(spacing: 14) {
                    Image(systemName: "globe")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(palette.sage)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    Text("Follow device timezone")
                }
            }
            .tint(palette.sage)
            .accessibilityIdentifier("followDeviceTimeZoneToggle")
        } header: {
            Text("Display & time")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Dims the whole app. Applies to this iPhone only.")
                Text(
                    verbatim: TodayFormat(language: locale.language.languageCode?.identifier == "sv" ? "sv" : "en")
                        .timeZoneFooter(
                            followsDevice: profile.followsDeviceTimeZone, device: .current)
                )
                .accessibilityIdentifier("timeZoneFooter")
            }
        }
    }

    /// The schedule in effect while following: the selected baby's night window.
    private var followedWindow: some View {
        let window = baby?.nightWindow ?? .default
        return LabeledContent {
            Text(
                verbatim: "\(TodayFormat.clockMinute(window.startMinute))–\(TodayFormat.clockMinute(window.endMinute))"
            )
            .monospacedDigit()
        } label: {
            if let name = baby?.name {
                Text("Follows \(name)'s night window")
            } else {
                Text("Follows the night window")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("nightModeFollowsBaby")
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(UltraDim.amber)
            .frame(width: 26)
            .accessibilityHidden(true)
    }

    private func binding(_ key: WritableKeyPath<NightModeSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { profile.nightMode[keyPath: key] },
            set: {
                var settings = profile.nightMode
                settings[keyPath: key] = $0
                profile.setNightMode(settings)
            })
    }

    private func timeRow(_ title: LocalizedStringKey, _ key: WritableKeyPath<NightModeSettings, Int>, id: String)
        -> some View
    {
        let calendar = Self.appCalendar
        let today = AppClock.now()
        return DatePicker(
            selection: Binding(
                get: {
                    let minute = profile.nightMode[keyPath: key]
                    return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: today) ?? today
                },
                set: {
                    let time = calendar.dateComponents([.hour, .minute], from: $0)
                    var settings = profile.nightMode
                    settings[keyPath: key] = (time.hour ?? 0) * 60 + (time.minute ?? 0)
                    profile.setNightMode(settings)
                }),
            displayedComponents: .hourAndMinute
        ) {
            Text(title)
        }
        .environment(\.timeZone, AppTimeZone.current)
        .environment(\.locale, Locale(identifier: profile.language.code == "sv" ? "sv_SE" : "en_GB"))
        .accessibilityIdentifier(id)
    }
}

/// A round avatar with the name's initial; `?` without one (PWA `Avatar.svelte`).
struct InitialAvatar: View {
    @Environment(\.palette) private var palette
    let name: String?
    var size: CGFloat = 40
    var color: Color?

    var body: some View {
        Text(verbatim: name?.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?")
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(color == nil ? palette.textSecondary : palette.bg)
            .frame(width: size, height: size)
            .background(color ?? palette.surfaceNested, in: .circle)
            .accessibilityHidden(true)
    }
}

// MARK: Account

/// Local caregiver display name and UI language (`en`/`sv`), saved to `LocalProfileStore`.
struct AccountView: View {
    @Environment(\.palette) private var palette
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
        .paletteNavigationTitle(Text("Account"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) { PendingLabel(title: "Save", pending: saving, tint: palette.sage) }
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

/// iCloud sync and caregiver sharing, tracking preferences, and deleting (owner) or leaving
/// (caregiver it was shared with) the household.
struct SettingsHouseholdView: View {
    @Environment(\.palette) private var palette
    let store: SettingsStore
    let format: TodayFormat

    @State private var confirmingDelete = false
    @State private var confirmingLeave = false

    var body: some View {
        GroupedList {
            if let household = store.household {
                SharingSection(store: store, format: format)
                if let preferences = household.preferences {
                    TrackingSection(store: store, preferences: preferences)
                }
                Section {
                    ImportBackupButton(session: store.session)
                } footer: {
                    Text("Import a BabyTabs backup (JSON). Anything already here is kept.")
                }
                dangerZone
            } else if let error = store.loadError {
                ErrorText(error: error).clearRow()
            } else {
                ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            }
        }
        .paletteNavigationTitle(Text("Household"))
        .onAppear { Task { await reload() } }
        .onChange(of: store.session.syncGeneration) { Task { await reload() } }
        .alert(Text(SettingsStore.ownerDeleteWarning), isPresented: $confirmingDelete) {
            Button("Delete household", role: .destructive) { Task { await store.delete() } }
                .accessibilityIdentifier("confirmDeleteHouseholdButton")
            Button("Cancel", role: .cancel) {}
        }
        .alert(Text(SettingsStore.leaveWarning), isPresented: $confirmingLeave) {
            Button("Leave household", role: .destructive) { store.leave() }
                .accessibilityIdentifier("confirmLeaveHouseholdButton")
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: inviteShown) {
            if let invite = store.invite {
                CloudSharingView(
                    share: invite.share, container: invite.container, title: String(localized: "BabyTabs household")
                )
                .ignoresSafeArea()
            }
        }
    }

    private func reload() async {
        await store.load()
        await store.loadSharing()
    }

    private var inviteShown: Binding<Bool> {
        Binding(
            get: { store.invite != nil },
            set: { shown in
                guard !shown else { return }
                store.invite = nil
                Task { await store.loadSharing() }
            }
        )
    }

    private var dangerZone: some View {
        Section {
            if store.isParticipant {
                Button(role: .destructive) {
                    confirmingLeave = true
                } label: {
                    Text("Leave shared household")
                }
                .foregroundStyle(palette.danger)
                .accessibilityIdentifier("leaveHouseholdButton")
            } else {
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    PendingLabel(title: "Delete household", pending: store.deleting, tint: palette.danger)
                }
                .foregroundStyle(palette.danger)
                .disabled(store.deleting)
                .accessibilityIdentifier("deleteHouseholdButton")
            }
        } footer: {
            ErrorText(error: store.error)
        }
    }
}

/// Sync status, then: the owner's invite button and caregivers, or who shared it with this user.
private struct SharingSection: View {
    @Environment(\.palette) private var palette
    let store: SettingsStore
    let format: TodayFormat

    var body: some View {
        Section {
            SyncStatusRow(status: store.syncStatus, format: format)
            if store.isParticipant {
                if let owner = store.sharing?.ownerName {
                    LabeledContent("Shared by") { Text(verbatim: owner) }
                        .accessibilityIdentifier("householdOwnerRow")
                }
            } else {
                Button {
                    Task { await store.prepareInvite(title: String(localized: "BabyTabs household")) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.badge.plus")
                            .frame(width: 26)
                            .accessibilityHidden(true)
                        PendingLabel(
                            title: caregivers.isEmpty ? "Invite caregivers" : "Manage caregivers",
                            pending: store.preparingInvite, tint: palette.sage)
                    }
                    .foregroundStyle(store.syncStatus == .available ? palette.sage : palette.textSecondary)
                }
                .disabled(store.syncStatus != .available || store.preparingInvite)
                .accessibilityIdentifier("inviteCaregiversButton")
            }
            // Two caregivers can share a display name.
            ForEach(Array(caregivers.enumerated()), id: \.offset) { _, name in
                HStack(spacing: 12) {
                    InitialAvatar(name: name, size: 26)
                    Text(verbatim: name).foregroundStyle(palette.textPrimary)
                }
                .accessibilityIdentifier("caregiverRow")
            }
        } header: {
            Text("Sharing")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !store.isParticipant {
                    Text("Caregivers you invite see and log everything for every baby in this household.")
                }
                if store.inviteFailed {
                    Text("Could not open sharing. Please try again.")
                        .foregroundStyle(palette.danger)
                        .accessibilityIdentifier("inviteError")
                }
            }
        }
    }

    private var caregivers: [String] { store.sharing?.caregiverNames ?? [] }
}

/// What iCloud sync is doing; local logging works in every state.
private struct SyncStatusRow: View {
    @Environment(\.palette) private var palette
    let status: CloudSyncManager.Status?
    let format: TodayFormat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(status == .available ? palette.sage : palette.textSecondary)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("iCloud sync")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(palette.textPrimary)
                Text(verbatim: format.syncStatusDetail(status))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("syncStatusRow")
    }

    private var symbol: String {
        switch status {
        case .available: "checkmark.icloud"
        case .starting: "icloud"
        case nil: "icloud.slash"
        default: "exclamationmark.icloud"
        }
    }
}

/// "What we track" and the vitamin D reminder. Edits are optimistic and every control is disabled
/// while a save is in flight, so a tap can't race the one before it.
private struct TrackingSection: View {
    @Environment(\.palette) private var palette
    let store: SettingsStore
    let preferences: HouseholdPreferences

    var body: some View {
        Section {
            toggle(
                "Sleep", \.trackSleep, id: "trackSleepToggle", image: EventKind.sleep.image, color: palette.tint(.sleep)
            )
            napPredictionToggle
            toggle(
                "Feeds", \.trackFeed, id: "trackFeedToggle", image: EventKind.breastfeed.image,
                color: palette.tint(.breastfeed))
            toggle(
                "Diapers", \.trackDiaper, id: "trackDiaperToggle", image: EventKind.diaper.image,
                color: palette.tint(.diaper))
            toggle(
                "Vitamin D", \.trackVitaminD, id: "trackVitaminDToggle", image: EventKind.vitaminD.image,
                color: palette.tint(.vitaminD))
            // Today's development line's symbol and accent.
            toggle(
                "Development", \.trackDevelopment, id: "trackDevelopmentToggle", image: Image(systemName: "sparkles"),
                color: palette.sage)
        } header: {
            Text("What we track")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Turn off what you don’t log. Anything already logged stays in the timeline.")
                Text("Shows when the next nap and bedtime are likely. Applies to this iPhone only.")
                Text("Hides the weekly note on Today and the development screen. Anything you have marked is kept.")
                if !preferences.trackSleep, !preferences.trackFeed, !preferences.trackDiaper, !preferences.trackVitaminD
                {
                    Text("Nothing is tracked — your home screen will just show the timeline.")
                        .accessibilityIdentifier("nothingTracked")
                }
            }
        }
        Section {
            // Disabled rather than hidden while vitamin D is off, so the dependency stays visible.
            toggle(
                "Warn if the dose is late", \.vitaminDWarningEnabled, id: "vitaminDWarningToggle",
                color: palette.tint(.vitaminD), enabled: preferences.trackVitaminD)
            Picker("Warn from", selection: binding(\.vitaminDWarningHour)) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(verbatim: String(format: "%02d:00", hour)).tag(hour)
                }
            }
            .pickerStyle(.menu)
            .tint(palette.textSecondary)
            .disabled(store.savingPreferences || !preferences.trackVitaminD || !preferences.vitaminDWarningEnabled)
            .accessibilityIdentifier("vitaminDWarningHourPicker")
        } header: {
            // Not "Vitamin D reminder": that is the notification on Settings home (SWF-69).
            Text("Vitamin D on Today")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !preferences.trackVitaminD {
                    Text("Turn vitamin D tracking on to use the reminder.")
                }
                if store.preferencesFailed {
                    Text("Could not save. Please try again.")
                        .foregroundStyle(palette.danger)
                        .accessibilityIdentifier("preferencesError")
                }
            }
        }
    }

    /// Per iPhone, so it saves at once rather than through the household's preferences (SWF-59 B).
    /// Disabled rather than hidden while sleep is off, like the vitamin D reminder.
    private var napPredictionToggle: some View {
        let profile = store.session.profile
        return Toggle(isOn: Binding(get: { profile.showsNapPrediction }, set: { profile.setShowsNapPrediction($0) })) {
            HStack(spacing: 14) {
                Image(systemName: "moon.stars")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(palette.tint(.sleep))
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text("Nap prediction")
            }
        }
        .tint(palette.tint(.sleep))
        .disabled(!preferences.trackSleep)
        .accessibilityIdentifier("napPredictionToggle")
    }

    private func toggle(
        _ label: LocalizedStringKey, _ keyPath: WritableKeyPath<HouseholdPreferences, Bool>, id: String,
        image: Image? = nil, color: Color, enabled: Bool = true
    ) -> some View {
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
