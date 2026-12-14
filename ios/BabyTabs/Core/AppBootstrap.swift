import Foundation
import OSLog
import Observation
import SwiftData

/// Opens the on-disk store at launch; on failure it stays failed (never an in-memory fallback,
/// which would silently drop what caregivers log) until `retry()` succeeds (SWF-64).
@Observable
final class AppBootstrap {
    enum State {
        case ready(AppSession)
        case failed(StorageOpenError)
    }

    private(set) var state: State
    /// Read before the store opens so the recovery screen follows the chosen language; replaced once
    /// the store is prepared and shared with the session, so language changes reach the root locale.
    private(set) var profile: LocalProfileStore
    private(set) var retryCount = 0

    var session: AppSession? {
        if case .ready(let session) = state { session } else { nil }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let openContainer: () -> Result<ModelContainer, StorageOpenError>
    @ObservationIgnored private let prepareContainer: (ModelContainer, UserDefaults) -> Void
    @ObservationIgnored private let makeSession: (ModelContainer, LocalProfileStore) -> AppSession
    @ObservationIgnored private let onFailure: (StorageOpenError) -> Void

    static let log = Logger(subsystem: "com.narvallabs.babytabs", category: "LocalStore")

    init(
        defaults: UserDefaults = .standard,
        openContainer: @escaping () -> Result<ModelContainer, StorageOpenError>,
        prepareContainer: @escaping (ModelContainer, UserDefaults) -> Void = {
            applyDebugSeed(container: $0, defaults: $1)
        },
        makeSession: @escaping (ModelContainer, LocalProfileStore) -> AppSession,
        onFailure: @escaping (StorageOpenError) -> Void = {
            log.error("Local store failed to open: \($0.logSummary, privacy: .public)")
        }
    ) {
        self.defaults = defaults
        self.openContainer = openContainer
        self.prepareContainer = prepareContainer
        self.makeSession = makeSession
        self.onFailure = onFailure
        profile = LocalProfileStore(defaults: defaults)
        state = .failed(StorageOpenError(category: .unknown, diagnosticCode: ""))  // replaced by open()
        open()
    }

    func retry() {
        guard session == nil else { return }
        if !open() { retryCount += 1 }
    }

    @discardableResult
    private func open() -> Bool {
        switch openContainer() {
        case .success(let container):
            prepareContainer(container, defaults)
            // The Debug seed writes the caregiver name to defaults; read it before routing.
            profile = LocalProfileStore(defaults: defaults)
            state = .ready(makeSession(container, profile))
            return true
        case .failure(let failure):
            onFailure(failure)
            state = .failed(failure)
            return false
        }
    }

    static func applyDebugSeed(container: ModelContainer, defaults: UserDefaults) {
        #if DEBUG
        LocalSeed.applyLaunchArguments(container: container, defaults: defaults, now: AppClock.now())
        // A seed wipes the language and switches: launch arguments win again afterwards.
        SharedStorage.applyLaunchArguments(to: defaults)
        #endif
    }
}
