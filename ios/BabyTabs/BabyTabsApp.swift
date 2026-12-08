//
//  BabyTabsApp.swift
//  BabyTabs
//

import SwiftData
import SwiftUI

@main
struct BabyTabsApp: App {
    @State private var profile: LocalProfileStore
    @State private var session: AppSession

    init() {
        let container: ModelContainer
        do {
            container = try LocalModelContainer.make()
        } catch {
            // Fall back to an in-memory container if on-disk initialization ever fails.
            container = try! LocalModelContainer.make(inMemory: true)
        }
        #if DEBUG
        LocalSeed.applyLaunchArguments(container: container)
        #endif
        let profile = LocalProfileStore()
        let store = LocalStore(container: container, profile: profile)
        _profile = State(initialValue: profile)
        _session = State(initialValue: AppSession(store: store, profile: profile))
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, language: profile.language)
                .environment(\.locale, profile.language.locale)
                // Dark is the only design; Info.plist's UIUserInterfaceStyle forces it for UIKit too.
                .preferredColorScheme(.dark)
        }
    }
}
