import SwiftUI

/// The household's babies, each opening Edit baby, and "+ Add baby" (PWA
/// `routes/settings/babies/+page.svelte`). Add is a pushed form rather than the PWA's inline card
/// (spec A5).
struct SettingsBabiesView: View {
    let store: SettingsStore
    let format: TodayFormat

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: "Babies")
                if let household = store.household {
                    ForEach(household.babies, id: \.id) { baby in
                        NavigationLink(value: TodayDestination.editBaby(baby.id)) { card(baby) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("babyCard-\(baby.name)")
                    }
                    NavigationLink(value: TodayDestination.addBaby) {
                        Text("+ Add baby")
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.sage)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.card)
                                    .strokeBorder(Theme.Colors.sageTintBorder, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                            )
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("addBabyCard")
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
        // Again on every return from Add or Edit.
        .onAppear { Task { await store.load() } }
    }

    private func card(_ baby: Baby) -> some View {
        HStack(spacing: 14) {
            InitialAvatar(name: baby.name, size: 44, color: baby.avatarColor.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: baby.name)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(verbatim: format.born(birthDate: baby.birthDate, now: .now))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.Colors.textTertiary)
        }
        .padding(16)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .contentShape(.rect)
    }
}

/// Add baby (`babyId == nil`) and Edit baby (PWA `routes/settings/babies/[babyId]`), with the
/// onboarding form's fields and rules. Edit reads the baby itself, because only `GET /babies/{id}`
/// carries the due date, and saves all four fields. Save and Remove return to the list.
struct SettingsBabyFormView: View {
    let session: AppSession
    let babyId: UUID?

    private let today = OnboardingRules.today()
    @State private var loaded = false
    @State private var name = ""
    @State private var birthDate = OnboardingRules.today()
    @State private var dueDate: String?
    @State private var avatarColor = AvatarColor.sage
    @State private var saving = false
    @State private var removing = false
    @State private var confirmingRemove = false
    @State private var error: FlowError?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: babyId == nil ? "Add baby" : "Edit baby")
                if loaded {
                    BabyFormFields(today: today, name: $name, birthDate: $birthDate, dueDate: $dueDate, avatarColor: $avatarColor)
                    ErrorText(error: error)
                    Button(action: save) { PendingLabel(title: babyId == nil ? "Add baby" : "Save changes", pending: saving) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(newBaby == nil || saving || removing)
                        .padding(.top, 8)
                        .accessibilityIdentifier("saveBabyButton")
                    if babyId != nil {
                        Button { confirmingRemove = true } label: { PendingLabel(title: "Remove baby", pending: removing) }
                            .buttonStyle(DangerButtonStyle())
                            .disabled(saving || removing)
                            .padding(.top, 12)
                            .accessibilityIdentifier("removeBabyButton")
                    }
                } else if let error {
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
        .scrollDismissesKeyboard(.interactively)
        .task { await load() }
        .alert("Remove this baby? This cannot be undone.", isPresented: $confirmingRemove) {
            Button("Remove baby", role: .destructive, action: remove)
                .accessibilityIdentifier("confirmRemoveBabyButton")
            Button("Cancel", role: .cancel) {}
        }
    }

    private var newBaby: NewBaby? {
        OnboardingRules.newBaby(name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: avatarColor, today: today)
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
