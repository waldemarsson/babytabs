import Foundation

/// Is *this* server reachable, as opposed to "does the device have a network" (`Connectivity`).
/// Mirrors the PWA's `reachability.ts`: with the VPN off the phone has internet while every request
/// to the API fails, so only a probe can answer.
nonisolated enum Reachability {
    /// Liveness, not readiness: `/health/live` needs neither auth nor the database, so probing it
    /// through an outage costs the server nothing. `/health/ready` opens a DB connection.
    static let probePath = "/health/live"

    static let initialProbeDelay: Duration = .seconds(1)
    static let probeBackoffFactor = 2
    static let maxProbeDelay: Duration = .seconds(30)
    /// ~8 minutes of probing; Try again stays available after that.
    static let maxProbeAttempts = 20

    /// True when nothing answered (a transport failure), never for an error the server produced:
    /// a 500 means it is reachable. Only a hint; callers confirm it with a probe.
    static func isNetworkError(_ error: any Error) -> Bool {
        if case .unreachable = error as? APIError { return true }
        return false
    }
}

/// Polls with backoff until the server answers, then calls `onReachable` (PWA
/// `watchReachability`). `onReachable` returns whether it acted: `true` stops the watcher, `false`
/// keeps it going on the same backoff. Nothing runs while the app isn't active; becoming active
/// probes at once.
final class ReachabilityWatcher {
    typealias Sleep = (Duration) async throws -> Void

    private let probe: () async -> Bool
    private let sleep: Sleep
    private let onReachable: () -> Bool
    private var task: Task<Void, Never>?
    private var delay = Reachability.initialProbeDelay
    private var attempts = 0
    private var active: Bool
    private var stopped = false

    init(active: Bool = true, probe: @escaping () async -> Bool, sleep: @escaping Sleep = { try await Task.sleep(for: $0) }, onReachable: @escaping () -> Bool) {
        self.active = active
        self.probe = probe
        self.sleep = sleep
        self.onReachable = onReachable
    }

    func start() {
        schedule()
    }

    /// Follows the scene phase. Coming back is the strongest hint that something changed, so it
    /// probes now rather than waiting out a backed-off delay nobody saw.
    func setActive(_ isActive: Bool) {
        active = isActive
        task?.cancel()
        task = nil
        guard isActive, !stopped else { return }
        delay = Reachability.initialProbeDelay
        task = Task { await run() }
    }

    func stop() {
        stopped = true
        task?.cancel()
        task = nil
    }

    private func schedule() {
        guard !stopped, active, attempts < Reachability.maxProbeAttempts else { return }
        let wait = delay
        delay = min(delay * Reachability.probeBackoffFactor, Reachability.maxProbeDelay)
        task = Task {
            do { try await sleep(wait) } catch { return }
            await run()
        }
    }

    private func run() async {
        guard !stopped, active, !Task.isCancelled else { return }
        attempts += 1
        let reachable = await probe()
        guard !stopped, !Task.isCancelled else { return }
        if reachable && onReachable() { return }
        // Still down, or up but declined: keep watching on the same backoff. Not reset to the
        // minimum on a decline, which would burn the attempt cap inside the guard's window.
        schedule()
    }
}

/// Refuses a second automatic recovery within `window` and any after `maxRecoveries` (PWA
/// `canAutoReload`/`markAutoReload`). Lives as long as the process, the native `sessionStorage`.
/// Try again ignores it: a user asking again is not a loop.
final class AutoRecoverGuard {
    static let window: TimeInterval = 30
    static let maxRecoveries = 3

    private let now: () -> Date
    private var count = 0
    private var last: Date?

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    func canAutoRecover() -> Bool {
        guard count < Self.maxRecoveries else { return false }
        guard let last else { return true }
        return now().timeIntervalSince(last) > Self.window
    }

    func markAutoRecover() {
        count += 1
        last = now()
    }
}
