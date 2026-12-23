import BabyTabsCore
import SwiftUI

/// Shows the screen the session decides.
struct RootView: View {
    let session: AppSession
    let language: LanguageSetting
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            switch session.screen {
            case .launching:
                ProgressView()
                    .tint(palette.sage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.bg)
            case .name: NameView(session: session, language: language)
            case .addBaby: AddBabyView(session: session)
            case .home: TodayView(session: session)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { monitorEnded }
        .task { await session.start() }
        .alert("Switch to the shared household?", isPresented: shareSwitchShown) {
            Button("Switch") { session.sync?.confirmShareSwitch() }
                .accessibilityIdentifier("confirmShareSwitchButton")
            Button("Keep mine", role: .cancel) { session.sync?.declineShareSwitch() }
        } message: {
            Text("The babies already on this iPhone are kept. Today will show the shared household.")
        }
        .alert("You no longer have access to the shared household.", isPresented: sharedRemovedShown) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Here rather than on Today, which leaves with its last baby, and not an alert: UIKit drops one that
    /// comes while the monitor's sheet or the Delete confirmation is still closing.
    @ViewBuilder
    private var monitorEnded: some View {
        if session.monitor.lostHousehold {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("The baby monitor has ended").font(Theme.Fonts.tileValue)
                    Text("The household or baby it was monitoring is no longer on this iPhone.")
                        .font(Theme.Fonts.rowTime)
                        .foregroundStyle(palette.textSecondary)
                }
                .foregroundStyle(palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("monitorHouseholdLost")
                Spacer(minLength: 0)
                Button {
                    session.monitor.stop()
                } label: {
                    Image(systemName: "xmark")
                        .font(Theme.Fonts.tileValue)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
                .accessibilityIdentifier("closeMonitorHouseholdLost")
            }
            .padding(12)
            .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.bottom, 8)
            .background(palette.bg)
        }
    }

    /// An accepted invite while this iPhone already has babies of its own.
    private var shareSwitchShown: Binding<Bool> {
        Binding(
            get: { session.sync?.pendingShareSwitch != nil },
            set: { if !$0, session.sync?.pendingShareSwitch != nil { session.sync?.declineShareSwitch() } }
        )
    }

    /// The owner stopped sharing or removed this caregiver.
    private var sharedRemovedShown: Binding<Bool> {
        Binding(
            get: { session.sync?.sharedHouseholdRemoved == true },
            set: { if !$0 { session.sync?.sharedHouseholdRemoved = false } }
        )
    }
}
