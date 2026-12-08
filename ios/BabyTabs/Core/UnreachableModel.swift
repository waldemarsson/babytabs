import Foundation
import Observation

/// The unreachable screen's behavior (PWA `UnreachableScreen.svelte`): Try again probes before it
/// retries, and while the screen is up a watcher recovers by itself once the API answers, bounded
/// by the session's `AutoRecoverGuard`. Recovery is `AppSession.start()`, the native reload.
@Observable
final class UnreachableModel {
    private(set) var probing = false

    @ObservationIgnored private let probe: () async -> Bool
    @ObservationIgnored private let recover: () async -> Void
    @ObservationIgnored private let recoveryGuard: AutoRecoverGuard
    @ObservationIgnored private let sleep: ReachabilityWatcher.Sleep
    @ObservationIgnored private var watcher: ReachabilityWatcher?
    @ObservationIgnored private var active = true

    init(
        probe: @escaping () async -> Bool,
        recover: @escaping () async -> Void,
        recoveryGuard: AutoRecoverGuard,
        sleep: @escaping ReachabilityWatcher.Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.probe = probe
        self.recover = recover
        self.recoveryGuard = recoveryGuard
        self.sleep = sleep
    }

    convenience init(session: AppSession) {
        self.init(probe: { await session.probe() }, recover: { await session.start() }, recoveryGuard: session.recoveryGuard)
    }

    /// Try again. Probing first leaves a still-dead server on this screen with its explanation
    /// instead of flashing the launch spinner; one probe at a time.
    func retry() async {
        guard !probing else { return }
        probing = true
        let reachable = await probe()
        probing = false
        if reachable { await recover() }
    }

    func startWatching(active: Bool) {
        watcher?.stop()
        self.active = active
        let watcher = ReachabilityWatcher(active: active, probe: probe, sleep: sleep) { [weak self] in
            self?.autoRecover() ?? true
        }
        watcher.start()
        self.watcher = watcher
    }

    func setActive(_ isActive: Bool) {
        active = isActive
        watcher?.setActive(isActive)
    }

    /// The device got a network back: worth checking now rather than after the backoff.
    func connectivityChanged(online: Bool) {
        guard online, active else { return }
        watcher?.setActive(true)
    }

    func stopWatching() {
        watcher?.stop()
        watcher = nil
    }

    /// The API is back, which doesn't prove the next launch check passes: declining (rather than
    /// stopping) keeps the watcher going, so recovery resumes once the guard's window passes.
    private func autoRecover() -> Bool {
        guard recoveryGuard.canAutoRecover() else { return false }
        recoveryGuard.markAutoRecover()
        Task { await recover() }
        return true
    }
}
