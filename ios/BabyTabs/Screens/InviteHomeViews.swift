import SwiftUI
import UIKit

/// `routes/onboarding/invite`: shown once, after the first baby on the create path.
struct InviteView: View {
    let session: AppSession

    @State private var household: Household?
    @State private var error: FlowError?
    @State private var copied = false

    var body: some View {
        GroupedList {
            ScreenHeader(title: "Invite your partner", subtitle: Text("Share this code so they can join \(babyName)'s timeline."))
                .padding(.top, 12)
                .clearRow()
            if let household {
                Section("Invite code") {
                    Text(verbatim: household.inviteCode)
                        .font(.largeTitle.weight(.heavy))
                        .tracking(2.4)
                        .foregroundStyle(Theme.Colors.sage)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                        .accessibilityIdentifier("inviteCode")
                }
                // One button per row: a list row with several buttons sends a tap to all of them.
                ShareLink(item: household.inviteCode, subject: Text("BabyTabs invite code")) { Text("Share code") }
                    .buttonStyle(PrimaryButtonStyle())
                    .clearRow(edgeToEdge: true)
                    .accessibilityIdentifier("shareCodeButton")
                Button { copy(household.inviteCode) } label: { Text(copied ? "Copied!" : "Copy code") }
                    .buttonStyle(TextActionStyle())
                    .frame(maxWidth: .infinity)
                    .clearRow()
                    .accessibilityIdentifier("copyCodeButton")
            } else if error == nil {
                ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.vertical, 32).clearRow()
            }
            VStack(spacing: 10) {
                ErrorText(error: error)
                Button(action: session.finishInvite) { Text("Skip for now") }
                    .buttonStyle(TextActionStyle(muted: true))
                    .accessibilityIdentifier("skipButton")
            }
            .frame(maxWidth: .infinity)
            .clearRow()
        }
        .task { await load() }
    }

    private var babyName: Text {
        household?.babies.last.map { Text(verbatim: $0.name) } ?? Text("your baby")
    }

    private func load() async {
        do throws(FlowError) {
            household = try await session.loadHousehold()
        } catch {
            self.error = error
        }
    }

    private func copy(_ code: String) {
        UIPasteboard.general.string = code
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}
