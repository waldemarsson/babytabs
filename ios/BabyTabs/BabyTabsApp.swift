//
//  BabyTabsApp.swift
//  BabyTabs
//

import BabyTabsCore
import CloudKit
import SwiftData
import SwiftUI
import UIKit
import UserNotifications

@main
struct BabyTabsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var bootstrap: AppBootstrap

    init() {
        #if DEBUG
        if AppClock.isUITest { UIView.setAnimationsEnabled(false) }
        #endif
        let bootstrap = AppLaunch.bootstrap ?? Self.makeBootstrap()
        _bootstrap = State(initialValue: bootstrap)
        AppLaunch.bootstrap = bootstrap
    }

    /// Shared with `AppDelegate`, which builds it first when iOS launches the app in the background
    /// for a Live Activity or widget button before any scene exists.
    static func makeBootstrap() -> AppBootstrap {
        AppBootstrap(
            defaults: SharedStorage.sharedDefaults(),
            openContainer: Self.openContainer(),
            makeSession: { container, profile in
                let store = LocalStore(container: container, profile: profile, now: AppClock.now)
                let sync = CloudSyncManager.isDisabled ? nil : CloudSyncManager.make(store: store)
                // UI tests stay silent and skip the timer tick, so runners without audio hardware go idle.
                let audioSession = SharedAudioSession()
                let noise =
                    AppClock.isUITest
                    ? NoisePlayer(
                        backend: SilentNoiseAudioBackend(), profile: profile, now: AppClock.now, tickInterval: nil)
                    : NoisePlayer(
                        backend: AVAudioNoiseBackend(session: audioSession), profile: profile, now: AppClock.now)
                let notifications = SystemNotificationCenter()
                let monitor = BabyMonitor(
                    network: monitorNetwork(store), audio: monitorAudio(audioSession), notifications: notifications,
                    noise: noise, profile: profile, battery: monitorBattery())
                return AppSession(
                    store: store, profile: profile, sync: sync, notifications: notifications,
                    noise: noise, monitor: monitor, liveActivity: liveActivityClient(),
                    widgetReloader: WidgetKitReloader())
            }
        )
    }

    private static func monitorAudio(_ session: SharedAudioSession) -> any MonitorAudioBackend {
        #if DEBUG
        if AppClock.isUITest { return DemoMonitorAudio(scenario: .current) }
        #endif
        let audio = AVMonitorAudioBackend(session: session)
        #if DEBUG
        if MonitorLaunch.isRequested { return SyntheticMonitorAudioBackend(playback: audio) }
        #endif
        return audio
    }

    private static func monitorNetwork(_ store: LocalStore) -> any MonitorNetwork {
        #if DEBUG
        if let network = MonitorLaunch.network { return network }
        // UI tests never ask for Local Network access.
        if AppClock.isUITest {
            return DemoMonitorNetwork(scenario: .current, baby: { try? store.household()?.babies.last })
        }
        #endif
        return BonjourMonitorNetwork()
    }

    private static func monitorBattery() -> () -> MonitorBattery {
        #if DEBUG
        if let battery = MonitorLaunch.battery { return { battery } }
        #endif
        return BabyMonitor.deviceBattery
    }

    /// None before iOS 27: the widget extension that draws them needs it (SWF-191).
    static func liveActivityClient() -> any SleepLiveActivityClient {
        #if DEBUG
        // Smoke UI tests: no Live Activities piling up on the simulator's Lock Screen.
        if ProcessInfo.processInfo.arguments.contains("-babytabs-disable-live-activity") {
            return NoOpSleepLiveActivityClient()
        }
        #endif
        guard #available(iOS 27.0, *) else { return NoOpSleepLiveActivityClient() }
        return ActivityKitSleepClient()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-babytabs-preview-widgets") {
                    SleepWidgetPreviewGallery(language: bootstrap.profile.language.code)
                } else {
                    mainContent
                }
                #else
                mainContent
                #endif
            }
            .environment(\.locale, bootstrap.profile.language.locale)
            // Dark is the only design; Info.plist's UIUserInterfaceStyle forces it for UIKit too.
            .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            // Recovery stays explicit: becoming active never retries the store.
            if phase == .active, let session = bootstrap.session { Task { await session.becameActive() } }
        }
    }

    private var mainContent: some View {
        content.environment(\.palette, palette)
    }

    /// Ultra-Dim for every screen, recovery and onboarding included; Today re-reads it every second
    /// and for its selected baby (SWF-115).
    private var palette: Palette {
        Palette.current(
            bootstrap.profile.nightMode, at: AppClock.now(),
            window: bootstrap.session?.selectedBaby?.nightWindow ?? .default)
    }

    @ViewBuilder
    private var content: some View {
        switch bootstrap.state {
        case .ready(let session):
            RootView(session: session, language: bootstrap.profile.language)
                .onAppear {
                    // After a storage retry, launch's start ran while the store was failed.
                    AppLaunch.start(bootstrap)
                    guard let sync = session.sync else { return }
                    ShareAcceptance.handler = { metadata in Task { await sync.acceptShare(metadata) } }
                }
                .onOpenURL { url in
                    if let babyId = SleepLiveActivityDeepLink.babyId(from: url) {
                        session.openBaby(babyId, showsRunningSleep: true)
                    }
                }
        case .failed(let failure):
            StorageRecoveryView(failure: failure, retryCount: bootstrap.retryCount, onRetry: bootstrap.retry)
        }
    }

    private static func openContainer() -> () -> Result<ModelContainer, StorageOpenError> {
        #if DEBUG
        // `-babytabs-simulate-store-error` fails the first open (`always`: every open) so the recovery
        // screen and its retry can be tested.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-babytabs-simulate-store-error") {
            var failuresLeft = arguments.indices.contains(index + 1) && arguments[index + 1] == "always" ? Int.max : 1
            return {
                guard failuresLeft > 0 else { return openSharedStore() }
                failuresLeft -= 1
                return .failure(
                    StorageOpenError(category: .unknown, diagnosticCode: "com.narvallabs.babytabs.storage (1)"))
            }
        }
        #endif
        return { openSharedStore() }
    }

    /// The App Group store (SWF-73), migrated from the app's own sandbox on first launch.
    private static func openSharedStore() -> Result<ModelContainer, StorageOpenError> {
        SharedStorage.openStore(groupContainer: AppGroup.containerURL, legacyDirectory: .applicationSupportDirectory)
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
        // Before returning, so a reminder tap that launched the app reaches it (Apple's requirement).
        UNUserNotificationCenter.current().delegate = AppLaunch.router
        if AppLaunch.bootstrap == nil { AppLaunch.bootstrap = BabyTabsApp.makeBootstrap() }
        StopSleepLiveActivityIntent.handler = { eventId in await AppLaunch.stopSleep(eventId: eventId) }
        ToggleSleepWidgetIntent.handler = { babyId, stopEventId in
            await AppLaunch.toggleSleep(babyId: babyId, stopEventId: stopEventId)
        }
        // A silent push launches the app without a scene: sync and reminders start here, not in a view.
        AppLaunch.start(AppLaunch.bootstrap)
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
