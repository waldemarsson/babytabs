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
            case .name: NameView(session: session, language: language)
            case .addBaby: AddBabyView(session: session)
            case .home: TodayView(session: session)
            }
        }
        .task { await session.start() }
    }
}
