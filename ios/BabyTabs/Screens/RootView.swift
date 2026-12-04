import SwiftUI

/// Shows the screen the session decides.
struct RootView: View {
    let session: AppSession
    let language: LanguageSetting

    var body: some View {
        Group {
            switch session.screen {
            case .launching:
                ProgressView()
                    .tint(Theme.Colors.sage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.Colors.bg)
            case .unreachable(let error):
                UnreachableView(error: error) { Task { await session.start() } }
            case .signIn: SignInView(session: session)
            case .name: NameView(session: session, language: language)
            case .household: HouseholdView(session: session)
            case .join: JoinView(session: session)
            case .addBaby: AddBabyView(session: session)
            case .invite: InviteView(session: session)
            case .home: TodayView(session: session)
            }
        }
        .task { await session.start() }
    }
}

/// The launch check couldn't reach the API or got a server error; cookies are kept.
struct UnreachableView: View {
    let error: APIError
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            message
                .font(Theme.Fonts.hero)
                .foregroundStyle(Theme.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("unreachableMessage")
            Button(action: retry) { Text("Try again") }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("retryButton")
            Spacer()
        }
        .screenLayout()
    }

    private var message: Text {
        switch error {
        case .unreachable: Text("Can't reach BabyTabs")
        case .server(let status), .http(let status, _): Text("Something went wrong (\(status))")
        default: Text("Something went wrong")
        }
    }
}
