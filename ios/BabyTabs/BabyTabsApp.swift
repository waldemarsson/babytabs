//
//  BabyTabsApp.swift
//  BabyTabs
//

import SwiftUI

@main
struct BabyTabsApp: App {
    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                // Dark is the only design; Info.plist's UIUserInterfaceStyle forces it for UIKit too.
                .preferredColorScheme(.dark)
        }
    }
}
