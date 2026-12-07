//
//  BabyTabsApp.swift
//  BabyTabs
//

import SwiftUI

@main
struct BabyTabsApp: App {
    @State private var language: LanguageSetting
    @State private var session: AppSession

    init() {
        Theme.registerFonts()
        #if DEBUG
        // UI tests start each launch signed out without reinstalling the app.
        if ProcessInfo.processInfo.arguments.contains("-babytabs-reset-session") {
            for cookie in HTTPCookieStorage.shared.cookies(for: APIConfiguration.baseURL) ?? [] {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
        #endif
        let language = LanguageSetting()
        _language = State(initialValue: language)
        _session = State(initialValue: AppSession(
            client: APIClient(baseURL: APIConfiguration.baseURL), language: language, connectivity: .system()
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, language: language)
                .environment(\.locale, language.locale)
                // Dark is the only design; Info.plist's UIUserInterfaceStyle forces it for UIKit too.
                .preferredColorScheme(.dark)
        }
    }
}
