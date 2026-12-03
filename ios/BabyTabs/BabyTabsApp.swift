//
//  BabyTabsApp.swift
//  BabyTabs
//

import SwiftUI

@main
struct BabyTabsApp: App {
    @State private var language = LanguageSetting()
    @State private var health = HealthCheck(client: APIClient(baseURL: APIConfiguration.baseURL))

    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            PlaceholderView(baseURL: APIConfiguration.baseURL, health: health, language: language)
                .environment(\.locale, language.locale)
                // Dark is the only design; Info.plist's UIUserInterfaceStyle forces it for UIKit too.
                .preferredColorScheme(.dark)
        }
    }
}
