import BabyTabsCore
import SwiftUI

/// Settings home (SWF-183): the babies, caregivers, what we track and your own name, then this iPhone's
/// reminders and display. An option shows only when it does something.
struct SettingsHomeView: View {
    @Environment(\.palette) private var palette
    let store: SettingsStore
    let format: TodayFormat
    @State private var importResult: ImportBackupResult?

    private static let importRowId = "importBackupRow"
    private var session: AppSession { store.session }

    var body: some View {
        ScrollViewReader { proxy in
            GroupedList {
                Section {
                    ForEach(session.household?.babies ?? [], id: \.id) { babyRow($0) }
                    NavigationLink(value: TodayDestination.addBaby) {
                        Text("Add baby").foregroundStyle(palette.sage)
                    }
                    .accessibilityIdentifier("addBabyCard")
                    row(
                        .settingsCaregivers, title: "Caregivers",
                        value: store.caregivers.map(\.name).joined(separator: ", "), id: "settingsCaregiversRow")
                    row(.settingsTracking, title: "What we track", id: "settingsTrackingRow")
                    row(
                        .settingsAccount, title: "Your name and language", value: session.caregiverName,
                        id: "settingsAccountRow")
                }
                RemindersSection(session: session)
                Section("Display") {
                    row(
                        .settingsNightMode, title: "Night mode", detail: "Black screen, amber text",
                        value: format.nightModeName(session.profile.nightMode.mode), id: "settingsNightModeRow")
                    row(
                        .settingsTimeZone, title: "Time zone",
                        value: format.timeZoneChoice(followsDevice: session.profile.followsDeviceTimeZone),
                        id: "settingsTimeZoneRow")
                }
                Section {
                    ImportBackupButton(
                        session: session, title: "Import a backup", result: $importResult, isRow: true
                    )
                    .id(Self.importRowId)
                } footer: {
                    Text("Import a BabyTabs backup (JSON). Anything already here is kept.")
                }
            }
            // Imported babies push the row down, so the page follows it.
            .onChange(of: importResult) { _, result in
                guard result != nil else { return }
                proxy.scrollTo(Self.importRowId, anchor: .center)
            }
        }
        .paletteNavigationTitle(Text("Settings"))
        // Again on every return, so the rows follow what the sub-screens changed.
        .onAppear { session.refreshHousehold() }
        // The names come from iCloud: the row shows only you until they are here.
        .loadsSharing(store)
    }

    private func babyRow(_ baby: Baby) -> some View {
        NavigationLink(value: TodayDestination.editBaby(baby.id)) {
            LabeledContent {
                Text(verbatim: format.babyAge(birthDate: baby.birthDate, now: AppClock.now()))
                    .foregroundStyle(palette.textSecondary)
            } label: {
                HStack(spacing: 10) {
                    InitialAvatar(
                        name: baby.name, size: 26, color: palette.isDim ? palette.sage : baby.avatarColor.color)
                    Text(verbatim: baby.name).foregroundStyle(palette.textPrimary)
                }
            }
            // The list would start the line under the name, not under the circle.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .accessibilityIdentifier("babyCard-\(baby.name)")
    }

    private func row(
        _ destination: TodayDestination, title: LocalizedStringKey, detail: LocalizedStringKey? = nil,
        value: String? = nil, id: String
    ) -> some View {
        NavigationLink(value: destination) {
            LabeledContent {
                if let value {
                    Text(verbatim: value).foregroundStyle(palette.textSecondary)
                }
            } label: {
                SettingLabel(title: Text(title), detail: detail.map { Text($0) })
            }
        }
        .accessibilityIdentifier(id)
        // A new row for a new value: the list keeps a row's height when names that arrive later wrap.
        .id("\(id)-\(value ?? "")")
    }
}

/// A setting's name, and what it means or needs in smaller text under it.
struct SettingLabel: View {
    let title: Text
    var detail: Text?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            title.foregroundStyle(palette.textPrimary)
            detail?
                .font(Theme.Fonts.note)
                .foregroundStyle(palette.textSecondary)
        }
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
        .paletteNavigationTitle(Text("Your name and language"))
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
