import Foundation
import Testing
@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct UnreachableModelTests {
    private let clock = ManualClock()
    private let probe = FakeProbe()
    private let recoveryGuard = AutoRecoverGuard()
    private let recoveries = Counter()

    final class Counter { var value = 0 }

    private func model(probeDelay: Duration? = nil) -> UnreachableModel {
        UnreachableModel(
            probe: { [clock, probe] in
                if let probeDelay { try? await clock.sleep(probeDelay) }
                return await probe()
            },
            recover: { [recoveries] in recoveries.value += 1 },
            recoveryGuard: recoveryGuard,
            sleep: { [clock] in try await clock.sleep($0) }
        )
    }

    // AC2

    @Test func tryAgainShowsCheckingWhileItProbes() async {
        let model = model(probeDelay: .seconds(1))
        let retry = Task { await model.retry() }
        await clock.settle()
        #expect(model.probing)
        await clock.advance(by: .seconds(1))
        await retry.value
        #expect(!model.probing)
    }

    @Test func aFailedProbeLeavesTheScreenAsItWas() async {
        probe.results = [false]
        let model = model()
        await model.retry()
        #expect(probe.calls == 1)
        #expect(recoveries.value == 0)
        #expect(!model.probing)
    }

    @Test func aSuccessfulProbeRecovers() async {
        probe.results = [true]
        let model = model()
        await model.retry()
        #expect(recoveries.value == 1)
    }

    @Test func tryAgainIgnoresTheAutoRecoverGuard() async {
        recoveryGuard.markAutoRecover()
        probe.results = [true]
        let model = model()
        await model.retry()
        #expect(recoveries.value == 1)
    }

    @Test func aSecondTapWhileProbingDoesNotProbeAgain() async {
        let model = model(probeDelay: .seconds(1))
        let first = Task { await model.retry() }
        await clock.settle()
        await model.retry()
        #expect(probe.calls == 0)
        await clock.advance(by: .seconds(1))
        await first.value
        #expect(probe.calls == 1)
    }

    // AC3

    @Test func theWatcherRecoversWithoutATap() async {
        probe.results = [false, false, true]
        let model = model()
        model.startWatching(active: true)
        await clock.advance(by: .seconds(10))
        #expect(recoveries.value == 1)
        model.stopWatching()
    }

    @Test func theWatcherWaitsOutTheGuardWindow() async {
        recoveryGuard.markAutoRecover()
        probe.results = Array(repeating: true, count: 20)
        let model = model()
        model.startWatching(active: true)
        await clock.advance(by: .seconds(5))
        // The guard declined, so nothing recovered yet; the watcher keeps going.
        #expect(recoveries.value == 0)
        #expect(probe.calls > 0)
        model.stopWatching()
    }

    @Test func noProbesOnceTheScreenIsGone() async {
        let model = model()
        model.startWatching(active: true)
        model.stopWatching()
        await clock.advance(by: .seconds(60))
        #expect(probe.calls == 0)
    }

    @Test func backgroundedThenForegroundedProbesAtOnce() async {
        probe.results = [true]
        let model = model()
        model.startWatching(active: false)
        await clock.advance(by: .seconds(30))
        #expect(probe.calls == 0)
        model.setActive(true)
        await clock.settle()
        #expect(recoveries.value == 1)
        model.stopWatching()
    }

    // AC8

    @Test func connectivityReturningProbesAtOnce() async {
        probe.results = [true]
        let model = model()
        model.startWatching(active: true)
        model.connectivityChanged(online: true)
        await clock.settle()
        #expect(probe.calls == 1)
        #expect(recoveries.value == 1)
        model.stopWatching()
    }

    @Test func connectivityReturningInTheBackgroundWaits() async {
        let model = model()
        model.startWatching(active: false)
        model.connectivityChanged(online: true)
        await clock.settle()
        #expect(probe.calls == 0)
        model.stopWatching()
    }
}
