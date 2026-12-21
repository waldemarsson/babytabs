import BabyTabsCore
import SwiftUI

/// The household's babies, each opening Edit baby, and "Add baby" (PWA
/// `routes/settings/babies/+page.svelte`). Add is a pushed form rather than the PWA's inline card
/// (spec A5).
struct SettingsBabiesView: View {
    let store: SettingsStore
    let format: TodayFormat

    var body: some View {
        GroupedList {
            if let household = store.household {
                Section {
                    ForEach(household.babies, id: \.id) { baby in
                        NavigationLink(value: TodayDestination.editBaby(baby.id)) { row(baby) }
                            .accessibilityIdentifier("babyCard-\(baby.name)")
                    }
                    NavigationLink(value: TodayDestination.addBaby) {
                        Label("Add baby", systemImage: "plus")
                            .foregroundStyle(Theme.Colors.sage)
                    }
                    .accessibilityIdentifier("addBabyCard")
                }
            } else if let error = store.loadError {
                ErrorText(error: error).clearRow()
            } else {
                ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            }
        }
        .navigationTitle(Text("Babies"))
        // Again on every return from Add or Edit.
        .onAppear { Task { await store.load() } }
    }

    private func row(_ baby: Baby) -> some View {
        HStack(spacing: 14) {
            InitialAvatar(name: baby.name, size: 40, color: baby.avatarColor.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: baby.name)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(verbatim: format.born(birthDate: baby.birthDate, now: .now))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}

/// Add baby (`babyId == nil`) and Edit baby (PWA `routes/settings/babies/[babyId]`), with the
/// onboarding form's fields and rules. Edit reads the baby itself, because only `GET /babies/{id}`
/// carries the due date, and saves all its fields, the night window included (SWF-114). Save and
/// Remove return to the list.
struct SettingsBabyFormView: View {
    let session: AppSession
    let babyId: UUID?

    private let today = OnboardingRules.today()
    @State private var loaded = false
    @State private var name = ""
    @State private var birthDate = OnboardingRules.today()
    @State private var dueDate: String?
    @State private var avatarColor = AvatarColor.sage
    @State private var nightWindow = NightWindow.default
    @State private var saving = false
    @State private var removing = false
    @State private var confirmingRemove = false
    @State private var error: FlowError?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GroupedList {
            if loaded {
                BabyFormFields(
                    today: today, name: $name, birthDate: $birthDate, dueDate: $dueDate, avatarColor: $avatarColor)
                NightWindowSection(window: $nightWindow)
                if error != nil {
                    ErrorText(error: error).clearRow()
                }
                if babyId != nil {
                    Section {
                        Button(role: .destructive) {
                            confirmingRemove = true
                        } label: {
                            PendingLabel(title: "Remove baby", pending: removing, tint: Theme.Colors.danger)
                        }
                        .disabled(saving || removing)
                        .accessibilityIdentifier("removeBabyButton")
                    }
                }
            } else if let error {
                ErrorText(error: error).clearRow()
            } else {
                ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            }
        }
        .navigationTitle(babyId == nil ? Text("Add baby") : Text("Edit baby"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) {
                    PendingLabel(title: babyId == nil ? "Add" : "Save", pending: saving, tint: Theme.Colors.sage)
                }
                .disabled(newBaby == nil || saving || removing)
                .accessibilityIdentifier("saveBabyButton")
            }
        }
        .task { await load() }
        .alert("Remove this baby? This cannot be undone.", isPresented: $confirmingRemove) {
            Button("Remove baby", role: .destructive, action: remove)
                .accessibilityIdentifier("confirmRemoveBabyButton")
            Button("Cancel", role: .cancel) {}
        }
    }

    private var newBaby: NewBaby? {
        OnboardingRules.newBaby(
            name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: avatarColor, today: today,
            nightWindow: nightWindow)
    }

    private func load() async {
        guard !loaded else { return }
        guard let babyId else {
            loaded = true
            return
        }
        do throws(FlowError) {
            let baby = try await session.baby(id: babyId)
            name = baby.name
            birthDate = baby.birthDate
            dueDate = baby.dueDate
            avatarColor = baby.avatarColor
            nightWindow = baby.nightWindow
            loaded = true
        } catch {
            self.error = error
        }
    }

    private func save() {
        guard let baby = newBaby, !saving else { return }
        saving = true
        error = nil
        Task {
            do throws(FlowError) {
                if let babyId {
                    try await session.updateBaby(id: babyId, baby)
                } else {
                    try await session.addSettingsBaby(baby)
                }
                dismiss()
            } catch {
                self.error = error
            }
            saving = false
        }
    }

    private func remove() {
        guard let babyId, !removing else { return }
        removing = true
        error = nil
        Task {
            do throws(FlowError) {
                // Removing the last baby re-routes to "Add your baby" instead.
                try await session.removeBaby(id: babyId)
                dismiss()
            } catch {
                self.error = error
            }
            removing = false
        }
    }
}

/// The baby's night window (SWF-114): 15-minute pickers that only offer valid pairs, shared with every
/// caregiver through iCloud, and a reset to 22:00–06:00 once changed.
private struct NightWindowSection: View {
    @Binding var window: NightWindow

    var body: some View {
        Section {
            picker(
                "Starts", options: window.startOptions(), id: "nightWindowStart",
                minute: Binding(
                    get: { window.startMinute },
                    set: { window = NightWindow(startMinute: $0, endMinute: window.endMinute) ?? window }))
            picker(
                "Ends", options: window.endOptions(), id: "nightWindowEnd",
                minute: Binding(
                    get: { window.endMinute },
                    set: { window = NightWindow(startMinute: window.startMinute, endMinute: $0) ?? window }))
            if window != .default {
                Button("Reset to default (22:00–06:00)") { window = .default }
                    .foregroundStyle(Theme.Colors.sage)
                    .accessibilityIdentifier("nightWindowReset")
            }
        } header: {
            Text("Night window")
        } footer: {
            Text(
                "Sleep that overlaps these hours counts as night. Shared with everyone in the household; earlier sleeps not marked by hand follow the new times."
            )
        }
    }

    private func picker(_ title: LocalizedStringKey, options: [Int], id: String, minute: Binding<Int>) -> some View {
        Picker(title, selection: minute) {
            ForEach(options, id: \.self) { Text(verbatim: TodayFormat.clockMinute($0)).tag($0) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(id)
    }
}
