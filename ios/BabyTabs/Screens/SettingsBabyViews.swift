import BabyTabsCore
import SwiftUI

/// The household's babies, each opening its page, and "Add baby" (PWA
/// `routes/settings/babies/+page.svelte`). Add is a pushed form rather than the PWA's inline card
/// (spec A5).
struct SettingsBabiesView: View {
    @Environment(\.palette) private var palette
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
                            .foregroundStyle(palette.sage)
                    }
                    .accessibilityIdentifier("addBabyCard")
                }
            } else if let error = store.loadError {
                ErrorText(error: error).clearRow()
            } else {
                ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            }
        }
        .paletteNavigationTitle(Text("Babies"))
        // Again on every return from Add or a baby's page.
        .onAppear { Task { await store.load() } }
    }

    private func row(_ baby: Baby) -> some View {
        HStack(spacing: 14) {
            InitialAvatar(name: baby.name, size: 40, color: palette.isDim ? palette.sage : baby.avatarColor.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: baby.name)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(palette.textPrimary)
                Text(verbatim: format.born(birthDate: baby.birthDate, now: .now))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}

/// Add baby (`babyId == nil`) and the baby's own page, titled with its saved name, with the onboarding
/// form's rules plus color and night hours (SWF-114). Save and Remove return to the list.
struct SettingsBabyFormView: View {
    @Environment(\.palette) private var palette
    let session: AppSession
    let babyId: UUID?

    private let today = OnboardingRules.today()
    @State private var loaded = false
    @State private var savedName = ""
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
                Section {
                    HStack {
                        Text("Name")
                        TextField("Baby's name", text: $name)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("babyNameField")
                    }
                    BabyDateRows(today: today, birthDate: $birthDate, dueDate: $dueDate)
                    BabyColorRow(avatarColor: $avatarColor)
                }
                NightWindowSection(window: $nightWindow)
                if error != nil {
                    ErrorText(error: error).clearRow()
                }
                if babyId != nil {
                    Section {
                        Button(role: .destructive) {
                            confirmingRemove = true
                        } label: {
                            PendingLabel(title: "Remove \(savedName)", pending: removing, tint: palette.danger)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .foregroundStyle(palette.danger)
                        .disabled(saving || removing)
                        .accessibilityIdentifier("removeBabyButton")
                    }
                }
            } else if let error {
                ErrorText(error: error).clearRow()
            } else {
                ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            }
        }
        .paletteNavigationTitle(babyId == nil ? Text("Add baby") : Text(verbatim: savedName))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) {
                    PendingLabel(title: babyId == nil ? "Add" : "Save", pending: saving, tint: palette.sage)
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
            savedName = baby.name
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

/// The baby's color as four swatches, the chosen one ringed.
private struct BabyColorRow: View {
    @Binding var avatarColor: AvatarColor
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            Text("Color")
            Spacer(minLength: 8)
            ForEach(AvatarColor.allCases, id: \.self) { color in
                Button {
                    avatarColor = color
                } label: {
                    Circle()
                        // Ultra-Dim keeps the four colors apart, dimmed; its primary text color rings the pick.
                        .fill(color.color.opacity(palette.isDim ? 0.4 : 1))
                        .frame(width: 32, height: 32)
                        .padding(4)
                        .overlay(
                            Circle().strokeBorder(avatarColor == color ? palette.textPrimary : .clear, lineWidth: 2))
                }
                // Borderless: each swatch takes its own tap, not the whole row.
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(color.name))
                .accessibilityAddTraits(avatarColor == color ? .isSelected : [])
                .accessibilityIdentifier("swatch-\(color.rawValue)")
            }
        }
    }
}

/// The baby's night window (SWF-114): 15-minute pickers that only offer valid pairs, shared with every
/// caregiver through iCloud, and a reset to 22:00–06:00 once changed.
private struct NightWindowSection: View {
    @Environment(\.palette) private var palette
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
                    .foregroundStyle(palette.sage)
                    .accessibilityIdentifier("nightWindowReset")
            }
        } header: {
            Text("Night")
        } footer: {
            Text(
                "Sleep that overlaps these hours counts as night sleep. Everyone in the household sees the same. Earlier sleep follows new hours too, unless you marked it by hand."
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
