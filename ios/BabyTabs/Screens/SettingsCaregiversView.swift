import SwiftUI

/// Settings › Caregivers (SWF-183): who logs in this household, inviting them, iCloud sync, and deleting
/// (owner) or leaving (someone it was shared with) the household. Without iCloud it shows only you.
struct SettingsCaregiversView: View {
    @Environment(\.palette) private var palette
    let store: SettingsStore
    let format: TodayFormat

    @State private var confirmingDelete = false
    @State private var confirmingLeave = false

    var body: some View {
        GroupedList {
            Section {
                // Two caregivers can share a display name.
                ForEach(Array(store.caregivers.enumerated()), id: \.offset) { _, caregiver in
                    LabeledContent {
                        Text(verbatim: format.caregiverRole(caregiver.role)).foregroundStyle(palette.textSecondary)
                    } label: {
                        Text(verbatim: caregiver.name).foregroundStyle(palette.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("caregiverRow")
                }
            } footer: {
                if store.isParticipant { explanation }
            }
            if !store.isParticipant {
                Section {
                    inviteButton
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if store.inviteFailed {
                            Text("Could not open sharing. Please try again.")
                                .foregroundStyle(palette.danger)
                                .accessibilityIdentifier("inviteError")
                        }
                        Text("They should install BabyTabs first, and then open the link.")
                        explanation
                    }
                }
            }
            if !others.isEmpty {
                Section("Other households on this iPhone") { ForEach(others, content: householdRow) }
            }
            if !store.isParticipant {
                Section {
                    NavigationLink(value: TodayDestination.joinHousehold) {
                        Text("Join a household").foregroundStyle(palette.textPrimary)
                    }
                    .accessibilityIdentifier("joinHouseholdRow")
                }
            }
            Section { syncRow }
            dangerZone
        }
        .paletteNavigationTitle(Text("Caregivers"))
        .loadsSharing(store)
        .task { await store.retryIfUnreachable() }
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

    private var others: [OtherHousehold] { store.session.otherHouseholds }

    /// A tap shows that household on Today instead (SWF-198).
    private func householdRow(_ household: OtherHousehold) -> some View {
        Button {
            store.session.switchHousehold(to: household.id)
        } label: {
            SettingLabel(
                title: Text(verbatim: household.babyNames.joined(separator: ", ")),
                detail: household.isOwn ? Text("Your own household") : Text("Shared household")
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .accessibilityIdentifier("otherHouseholdRow")
    }

    private var explanation: some View {
        Text("Everyone here sees and logs everything for every baby in the household.")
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

    private var inviteButton: some View {
        Button {
            Task { await store.prepareInvite(title: String(localized: "BabyTabs household")) }
        } label: {
            PendingLabel(
                title: store.hasInvited ? "Manage sharing" : "Invite a caregiver", pending: store.preparingInvite)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(store.syncStatus != .available || store.preparingInvite)
        .accessibilityIdentifier("inviteCaregiversButton")
        .clearRow(edgeToEdge: true)
    }

    /// What iCloud sync is doing; local logging works in every state.
    private var syncRow: some View {
        let status = format.syncStatus(
            store.syncStatus, sending: store.session.sync?.hasUnsentChanges == true,
            unreachable: store.session.sync?.isUnreachable == true)
        return LabeledContent {
            if let value = status.value {
                Text(verbatim: value).foregroundStyle(status.isUpToDate ? palette.sage : palette.textSecondary)
            }
        } label: {
            SettingLabel(title: Text("iCloud sync"), detail: status.detail.map { Text(verbatim: $0) })
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("syncStatusRow")
    }

    private var dangerZone: some View {
        Section {
            Button(role: .destructive) {
                if store.isParticipant { confirmingLeave = true } else { confirmingDelete = true }
            } label: {
                PendingLabel(
                    title: store.isParticipant ? "Leave shared household" : "Delete household",
                    pending: store.deleting, tint: palette.danger
                )
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(palette.danger)
            .disabled(store.deleting)
            .accessibilityIdentifier(store.isParticipant ? "leaveHouseholdButton" : "deleteHouseholdButton")
        } footer: {
            ErrorText(error: store.error)
        }
    }
}

extension View {
    /// Keeps `store.caregivers` current while the screen shows: on every return, when iCloud becomes
    /// available, and when another caregiver's changes arrive.
    func loadsSharing(_ store: SettingsStore) -> some View {
        func reload() {
            Task {
                await store.load()
                await store.loadSharing()
            }
        }
        return onAppear(perform: reload)
            .onChange(of: store.syncStatus) { reload() }
            .onChange(of: store.session.syncGeneration) { reload() }
    }
}
