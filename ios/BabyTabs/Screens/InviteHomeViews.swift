import SwiftUI
import UIKit

/// `routes/onboarding/invite`: shown once, after the first baby on the create path.
struct InviteView: View {
    let session: AppSession

    @State private var household: Household?
    @State private var error: FlowError?
    @State private var copied = false

    var body: some View {
        VStack(spacing: 16) {
            ScreenHeader(title: "Invite your partner", subtitle: Text("Share this code so they can join \(babyName)'s timeline."))
            if let household {
                VStack(spacing: 10) {
                    Text("Invite code")
                        .font(Theme.Fonts.micro)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.Colors.textTertiary)
                    Text(verbatim: household.inviteCode)
                        .font(.custom(Theme.fontFamily, size: 30, relativeTo: .largeTitle).weight(.heavy))
                        .tracking(2.4)
                        .foregroundStyle(Theme.Colors.sage)
                        .accessibilityIdentifier("inviteCode")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
                ShareLink(item: household.inviteCode, subject: Text("BabyTabs invite code")) { Text("Share code") }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("shareCodeButton")
                Button { copy(household.inviteCode) } label: { Text(copied ? "Copied!" : "Copy code") }
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("copyCodeButton")
            } else if error == nil {
                ProgressView().tint(Theme.Colors.sage).padding(.vertical, 32)
            }
            ErrorText(error: error)
            Button(action: session.finishInvite) { Text("Skip for now") }
                .buttonStyle(TextActionStyle(muted: true))
                .accessibilityIdentifier("skipButton")
            Spacer()
        }
        .screenLayout()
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
