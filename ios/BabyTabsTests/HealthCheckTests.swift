import Foundation
import Synchronization
import Testing
@testable import BabyTabs

@MainActor
struct HealthCheckTests {
    @Test func okOn200() async {
        let stub = Stub(routes: ["/api/v1/health/live": Reply(body: Data("Healthy".utf8))])
        let health = HealthCheck(client: stub.client())
        await health.check().value
        #expect(health.state == .ok)
    }

    @Test func failedWithTheMappedError() async {
        let stub = Stub { _ in throw URLError(.cannotConnectToHost) }
        let health = HealthCheck(client: stub.client())
        await health.check().value
        #expect(health.state == .failed(.unreachable(.cannotConnectToHost)))
    }

    @Test func showsCheckingAgainOnRetry() async throws {
        let calls = Mutex(0)
        let stub = Stub { _ in calls.withLock { $0 += 1; return $0 } == 1 ? Reply(status: 200) : nil }
        let health = HealthCheck(client: stub.client())
        await health.check().value
        #expect(health.state == .ok)
        let retry = health.check()
        #expect(health.state == .checking)
        retry.cancel()
    }

    /// Retry while a check is in flight: the old one is cancelled and only the new result shows.
    @Test(.timeLimit(.minutes(1)))
    func retryCancelsTheCheckInFlight() async throws {
        let calls = Mutex(0)
        let stub = Stub { _ in
            calls.withLock { $0 += 1; return $0 } == 1 ? nil : Reply(status: 503)
        }
        let health = HealthCheck(client: stub.client())
        let first = health.check()
        let deadline = ContinuousClock.now + .seconds(5)
        while stub.requests.isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        let second = health.check()
        await first.value
        #expect(first.isCancelled)
        await second.value
        #expect(health.state == .failed(.server(status: 503)))
        #expect(stub.requests.count == 2)
    }
}
