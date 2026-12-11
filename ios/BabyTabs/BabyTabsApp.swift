//
//  BabyTabsApp.swift
//  BabyTabs
//

import CloudKit
import SwiftData
import SwiftUI
import UIKit

@main
struct BabyTabsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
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
        LocalSeed.applyLaunchArguments(container: container, now: AppClock.now())
        if AppClock.isUITest { UIView.setAnimationsEnabled(false) }
        #endif
        let profile = LocalProfileStore()
        let store = LocalStore(container: container, profile: profile, now: AppClock.now)
        let sync = CloudSyncManager.isDisabled ? nil : CloudSyncManager.make(store: store)
        _profile = State(initialValue: profile)
        _session = State(initialValue: AppSession(store: store, profile: profile, sync: sync))
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, language: profile.language)
                .environment(\.locale, profile.language.locale)
                // Dark is the only design; Info.plist's UIUserInterfaceStyle forces it for UIKit too.
                .preferredColorScheme(.dark)
                .onAppear {
                    guard let sync = session.sync else { return }
                    ShareAcceptance.handler = { metadata in Task { await sync.acceptShare(metadata) } }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, let sync = session.sync { Task { await sync.resume() } }
        }
    }
}

/// Hands tapped iCloud invite links to sync; one opened before the UI is up waits for it.
enum ShareAcceptance {
    static var handler: ((CKShare.Metadata) -> Void)? {
        didSet {
            if let handler, let waiting { handler(waiting) }
            waiting = nil
        }
    }
    private static var waiting: CKShare.Metadata?

    static func accept(_ metadata: CKShare.Metadata) {
        if let handler { handler(metadata) } else { waiting = metadata }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // CKSyncEngine's database subscriptions wake the app with silent pushes.
        if !CloudSyncManager.isDisabled { application.registerForRemoteNotifications() }
        return true
    }

    func application(
        _ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Receives accepted CloudKit shares (`CKSharingSupported` in Info.plist).
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let metadata = connectionOptions.cloudKitShareMetadata { ShareAcceptance.accept(metadata) }
    }

    func windowScene(
        _ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        ShareAcceptance.accept(cloudKitShareMetadata)
    }
}
