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
