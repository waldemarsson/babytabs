import BabyTabsCore
import SwiftUI

/// Shows the screen the session decides.
struct RootView: View {
    let session: AppSession
    let language: LanguageSetting
    @Environment(\.palette) private var palette

    var body: some View {
        // Not a safe area inset: one that appears or grows covers what a scroll view shows at its top.
        VStack(spacing: 0) {
            monitorEnded
            joinNotice
            switch session.screen {
            case .launching:
                ProgressView()
                    .tint(palette.sage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.bg)
            case .name: NameView(session: session, language: language)
            case .start, .addBaby: SetupView(session: session)
            case .joining: JoiningView()
            case .home: TodayView(session: session)
            }
        }
        .background(palette.bg)
        .task { await session.start() }
        .alert("You no longer have access to the shared household.", isPresented: sharedRemovedShown) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Here rather than on Today, which leaves with its last baby, and not an alert: UIKit drops one that
    /// comes while the monitor's sheet or the Delete confirmation is still closing.
    @ViewBuilder
    private var monitorEnded: some View {
        if session.monitor.lostHousehold {
            NoticeStrip(
                title: "The baby monitor has ended",
                detail: "The household or baby it was monitoring is no longer on this iPhone.",
                id: "monitorHouseholdLost", close: ("closeMonitorHouseholdLost", { session.monitor.stop() }))
        }
    }

    /// How joining goes while Today is open, for the same reason not an alert: a sheet may be open (SWF-198).
    /// Setup has screens of its own for it, except that the name screen can only say it is under way.
    @ViewBuilder
    private var joinNotice: some View {
        if let sync = session.sync, [.home, .name].contains(session.screen) {
            if case .failed(let failure) = sync.join {
                NoticeStrip(
                    title: "Couldn't join the household", detail: failure.message, id: "joinFailed",
                    close: ("closeJoinFailed", { sync.dismissJoinFailure() })
                ) {
                    if failure.canRetry { RetryJoinButton(sync: sync) }
                }
            } else if session.screen == .home, sync.join == .joining {
                NoticeStrip(title: "Joining household…", isPending: true, id: "joiningStrip")
            } else if session.screen == .home, sync.pendingShareSwitch != nil {
                NoticeStrip(
                    title: "Switch to the shared household?",
                    detail:
                        "The babies already on this iPhone are kept. You can switch back in Settings › Caregivers.",
                    id: "shareSwitch"
                ) {
                    HStack(spacing: 24) {
                        Button("Switch") { sync.confirmShareSwitch() }
                            .accessibilityIdentifier("confirmShareSwitchButton")
                        Button("Keep mine") { sync.declineShareSwitch() }
                            .accessibilityIdentifier("declineShareSwitchButton")
                    }
                    .buttonStyle(TextActionStyle())
                }
            }
        }
    }

    /// The owner stopped sharing or removed this caregiver.
    private var sharedRemovedShown: Binding<Bool> {
        Binding(
            get: { session.sync?.sharedHouseholdRemoved == true },
            set: { if !$0 { session.sync?.sharedHouseholdRemoved = false } }
        )
    }
}

/// Something that happened outside the open screen, above it until it is closed or answered.
private struct NoticeStrip<Actions: View>: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    var isPending = false
    let id: String
    var close: (id: String, action: () -> Void)?
    @ViewBuilder var actions: Actions
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isPending { ProgressView().tint(palette.sage) }
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.Fonts.tileValue)
                    if let detail {
                        Text(detail)
                            .font(Theme.Fonts.rowTime)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .foregroundStyle(palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(id)
                actions
            }
            Spacer(minLength: 0)
            if let close {
                Button(action: close.action) {
                    Image(systemName: "xmark")
                        .font(Theme.Fonts.tileValue)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
                .accessibilityIdentifier(close.id)
            }
        }
        .padding(12)
        .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
        .padding(.horizontal, Theme.Spacing.screenHorizontal)
        .padding(.bottom, 8)
        .background(palette.bg)
    }
}

extension NoticeStrip where Actions == EmptyView {
    init(
        title: LocalizedStringKey, detail: LocalizedStringKey? = nil, isPending: Bool = false, id: String,
        close: (id: String, action: () -> Void)? = nil
    ) {
        self.init(title: title, detail: detail, isPending: isPending, id: id, close: close) { EmptyView() }
    }
}
