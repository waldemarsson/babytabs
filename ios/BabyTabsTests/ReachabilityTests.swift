import Foundation
import Testing
@testable import BabyTabs

// Mirrors the PWA's `reachability.test.ts`. Its two storage cases (an unparseable stored value,
// storage that throws) have no counterpart: the guard keeps its state in memory.

/// Virtual time for the watcher: `sleep` parks until `advance` passes its deadline.
@MainActor
final class ManualClock {
    private struct Sleeper {
        let id: UUID
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private(set) var now: Duration = .zero
    private var sleepers: [Sleeper] = []

    func sleep(_ duration: Duration) async throws {
        let id = UUID()
        let deadline = now + duration
        try await withTaskCancellationHandler {
            try await park(id: id, deadline: deadline)
        } onCancel: {
            Task { @MainActor in self.wake(id, throwing: CancellationError()) }
        }
    }

    private func park(id: UUID, deadline: Duration) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            if Task.isCancelled {
                continuation.resume(throwing: CancellationError())
            } else {
                sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
            }
        }
    }

    /// Moves time forward, waking each sleeper due on the way in deadline order and letting the
    /// woken work run before the next.
    func advance(by duration: Duration) async {
        let target = now + duration
        await settle()
        while let next = sleepers.filter({ $0.deadline <= target }).min(by: { $0.deadline < $1.deadline }) {
            now = next.deadline
            wake(next.id, throwing: nil)
            await settle()
        }
        now = target
    }

    /// Lets every ready main-actor task run. Bounded: the fakes never touch real I/O.
    func settle() async {
        for _ in 0..<100 { await Task.yield() }
    }

    private func wake(_ id: UUID, throwing error: (any Error)?) {
        guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return }
        let sleeper = sleepers.remove(at: index)
        if let error { sleeper.continuation.resume(throwing: error) } else { sleeper.continuation.resume() }
    }
}

/// A probe that answers from a script (`false` once it runs out) and counts its calls.
@MainActor
final class FakeProbe {
    var results: [Bool]
    private(set) var calls = 0

    init(_ results: [Bool] = []) { self.results = results }

    func callAsFunction() async -> Bool {
        calls += 1
        return results.isEmpty ? false : results.removeFirst()
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ReachabilityTests {
    // MARK: isNetworkError

    @Test func aTransportFailureIsANetworkError() {
        #expect(Reachability.isNetworkError(APIError.unreachable(.cannotConnectToHost)))
        #expect(Reachability.isNetworkError(APIError.unreachable(.timedOut)))
    }

    @Test func anHTTPFailureIsNotANetworkError() {
        #expect(!Reachability.isNetworkError(APIError.server(status: 500)))
        #expect(!Reachability.isNetworkError(APIError.http(status: 404, detail: nil)))
        #expect(!Reachability.isNetworkError(APIError.signedOut))
        #expect(!Reachability.isNetworkError(CancellationError()))
    }

    // MARK: probe

    @Test func probesTheLivenessEndpointWithoutACache() async throws {
        let stub = Stub(routes: ["/api/v1/health/live": Reply(status: 200)])
        _ = await stub.client().probe()
        let request = try #require(stub.requests.first)
        #expect(request.url?.path() == "/api/v1/health/live")
        #expect(request.httpMethod == "GET")
        #expect(request.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
    }

    @Test func isTrueWhenTheServerAnswersOK() async {
        let stub = Stub(routes: ["/api/v1/health/live": Reply(status: 200)])
        #expect(await stub.client().probe())
    }

    @Test func isFalseWhenTheServerAnswersButIsNotOK() async {
        let stub = Stub(routes: ["/api/v1/health/live": Reply(status: 503)])
        #expect(await !stub.client().probe())
    }

    @Test func isFalseNotThrownWhenNothingAnswers() async {
        let stub = Stub { _ in throw URLError(.cannotConnectToHost) }
        #expect(await !stub.client().probe())
    }

    // MARK: watcher

    private func watcher(_ probe: FakeProbe, clock: ManualClock, active: Bool = true, onReachable: @escaping () -> Bool) -> ReachabilityWatcher {
        ReachabilityWatcher(active: active, probe: { await probe() }, sleep: { try await clock.sleep($0) }, onReachable: onReachable)
    }

    @Test func doesNotProbeBeforeTheFirstInterval() async {
        let clock = ManualClock(), probe = FakeProbe()
        let watcher = watcher(probe, clock: clock) { true }
        watcher.start()
        await clock.advance(by: .milliseconds(999))
        #expect(probe.calls == 0)
        watcher.stop()
    }

    @Test func callsBackOnceTheServerAnswers() async {
        let clock = ManualClock(), probe = FakeProbe([false, true])
        var reached = 0
        let watcher = watcher(probe, clock: clock) { reached += 1; return true }
        watcher.start()
        await clock.advance(by: .seconds(30))
        #expect(reached == 1)
        watcher.stop()
    }

    @Test func stopsAfterTheFirstSuccess() async {
        let clock = ManualClock(), probe = FakeProbe([true, true, true])
        var reached = 0
        let watcher = watcher(probe, clock: clock) { reached += 1; return true }
        watcher.start()
        await clock.advance(by: .seconds(30))
        #expect(reached == 1)
        #expect(probe.calls == 1)
        watcher.stop()
    }

    @Test func keepsWatchingWhenTheCallerDeclines() async {
        let clock = ManualClock(), probe = FakeProbe(Array(repeating: true, count: 8))
        var reached = 0
        let watcher = watcher(probe, clock: clock) { reached += 1; return false }
        watcher.start()
        await clock.advance(by: .seconds(120))
        #expect(reached > 1)
        watcher.stop()
    }

    @Test func offersADecliningCallerARetryPast30sUnderTheCap() async {
        let clock = ManualClock(), probe = FakeProbe(Array(repeating: true, count: 20))
        var reached = 0
        let watcher = watcher(probe, clock: clock) { reached += 1; return false }
        watcher.start()
        await clock.advance(by: .seconds(30))
        let beforeWindowClosed = reached
        await clock.advance(by: .seconds(60))
        #expect(reached > beforeWindowClosed)
        watcher.stop()
    }

    @Test func backsOff() async {
        let clock = ManualClock(), probe = FakeProbe()
        let watcher = watcher(probe, clock: clock) { true }
        watcher.start()
        await clock.advance(by: .seconds(10))
        let early = probe.calls
        await clock.advance(by: .seconds(10))
        let late = probe.calls - early
        #expect(early > 0)
        #expect(late < early)
        watcher.stop()
    }

    @Test func givesUpAfterTheAttemptCap() async {
        let clock = ManualClock(), probe = FakeProbe()
        let watcher = watcher(probe, clock: clock) { true }
        watcher.start()
        await clock.advance(by: .seconds(3600))
        let settled = probe.calls
        await clock.advance(by: .seconds(3600))
        #expect(probe.calls == settled)
        #expect(settled == Reachability.maxProbeAttempts)
        watcher.stop()
    }

    @Test func doesNotProbeWhileTheAppIsInactive() async {
        let clock = ManualClock(), probe = FakeProbe()
        let watcher = watcher(probe, clock: clock, active: false) { true }
        watcher.start()
        await clock.advance(by: .seconds(30))
        #expect(probe.calls == 0)
        watcher.stop()
    }

    @Test func goingInactiveMidWatchStopsProbing() async {
        let clock = ManualClock(), probe = FakeProbe()
        let watcher = watcher(probe, clock: clock) { true }
        watcher.start()
        await clock.advance(by: .seconds(2))
        let before = probe.calls
        watcher.setActive(false)
        await clock.advance(by: .seconds(120))
        #expect(probe.calls == before)
        watcher.stop()
    }

    @Test func probesAtOnceWhenTheAppBecomesActive() async {
        let clock = ManualClock(), probe = FakeProbe([true])
        var reached = 0
        let watcher = watcher(probe, clock: clock, active: false) { reached += 1; return true }
        watcher.start()
        watcher.setActive(true)
        await clock.settle()
        #expect(reached == 1)
        watcher.stop()
    }

    @Test func becomingActiveAfterGivingUpProbesAgain() async {
        let clock = ManualClock(), probe = FakeProbe()
        let watcher = watcher(probe, clock: clock) { true }
        watcher.start()
        await clock.advance(by: .seconds(3600))
        let settled = probe.calls
        watcher.setActive(true)
        await clock.settle()
        #expect(probe.calls == settled + 1)
        watcher.stop()
    }

    @Test func stopsProbingOnceTornDown() async {
        let clock = ManualClock(), probe = FakeProbe()
        let watcher = watcher(probe, clock: clock) { true }
        watcher.start()
        watcher.stop()
        await clock.advance(by: .seconds(60))
        #expect(probe.calls == 0)
    }

    // MARK: auto-recover guard

    private final class Now {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
    }

    @Test func allowsTheFirstAutoRecovery() {
        #expect(AutoRecoverGuard().canAutoRecover())
    }

    @Test func refusesASecondInsideTheWindow() {
        let guardrail = AutoRecoverGuard()
        guardrail.markAutoRecover()
        #expect(!guardrail.canAutoRecover())
    }

    @Test func allowsAnotherOnceTheWindowHasPassed() {
        let now = Now()
        let guardrail = AutoRecoverGuard { now.date }
        guardrail.markAutoRecover()
        now.advance(AutoRecoverGuard.window + 1)
        #expect(guardrail.canAutoRecover())
    }

    @Test func stopsAllowingAtTheCeiling() {
        let now = Now()
        let guardrail = AutoRecoverGuard { now.date }
        for _ in 0..<AutoRecoverGuard.maxRecoveries {
            guardrail.markAutoRecover()
            now.advance(AutoRecoverGuard.window + 1)
        }
        #expect(!guardrail.canAutoRecover())
    }

    @Test func stillAllowsBelowTheCeilingAfterTheWindow() {
        let now = Now()
        let guardrail = AutoRecoverGuard { now.date }
        guardrail.markAutoRecover()
        now.advance(AutoRecoverGuard.window + 1)
        guardrail.markAutoRecover()
        now.advance(AutoRecoverGuard.window + 1)
        #expect(guardrail.canAutoRecover())
    }
}
