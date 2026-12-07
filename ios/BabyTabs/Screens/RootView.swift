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
                UnreachableView(session: session, error: error)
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

/// The launch check, or a Today read confirmed by a probe, couldn't reach the API (PWA
/// `UnreachableScreen.svelte`), or the launch check got a server error; cookies are kept. Only a
/// transport failure runs the watcher (spec D2): a 5xx means the server answered.
struct UnreachableView: View {
    let session: AppSession
    let error: APIError

    @State private var model: UnreachableModel
    @Environment(\.scenePhase) private var scenePhase

    init(session: AppSession, error: APIError) {
        self.session = session
        self.error = error
        _model = State(initialValue: UnreachableModel(session: session))
    }

    private var transport: Bool { Reachability.isNetworkError(error) }

    var body: some View {
        VStack(spacing: 14) {
            // Offline at launch (spec D1): the banner tells it apart from a VPN that is off.
            if !session.connectivity.isOnline {
                OfflineBanner()
            }
            Spacer()
            Image(systemName: "wifi.slash")
                .font(.system(size: 28))
                .foregroundStyle(Theme.Colors.danger)
                .accessibilityHidden(true)
            message
                .font(Theme.Fonts.hero)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityIdentifier("unreachableMessage")
            if transport {
                Text("BabyTabs runs on your home network. If you're away from home, check that your VPN is connected.")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: 280)
                    .accessibilityIdentifier("unreachableBody")
            }
            Button { Task { await model.retry() } } label: {
                PendingLabel(title: "Try again", pending: model.probing)
            }
            .buttonStyle(PrimaryButtonStyle())
            .frame(maxWidth: 260)
            .disabled(model.probing)
            .padding(.top, 6)
            .accessibilityIdentifier("retryButton")
            // Only the in-flight state is announced: recovery replaces this screen at once.
            Group {
                if model.probing { Text("Checking…") } else { Text(verbatim: " ") }
            }
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityIdentifier("unreachableStatus")
            Spacer()
        }
        .multilineTextAlignment(.center)
        .screenLayout()
        .onAppear {
            if transport { model.startWatching(active: scenePhase == .active) }
        }
        .onDisappear { model.stopWatching() }
        .onChange(of: scenePhase) { _, phase in model.setActive(phase == .active) }
        .onChange(of: session.connectivity.isOnline) { _, online in model.connectivityChanged(online: online) }
    }

    private var message: Text {
        switch error {
        case .unreachable: Text("Can't reach BabyTabs")
        case .server(let status), .http(let status, _): Text("Something went wrong (\(status))")
        default: Text("Something went wrong")
        }
    }
}
