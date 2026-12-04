import Foundation
import Observation

/// The placeholder screen's probe of `GET /api/v1/health/live` (anonymous, no DB work).
@Observable
final class HealthCheck {
    enum State: Equatable {
        case checking, ok, failed(APIError)
    }

    private(set) var state = State.checking
    @ObservationIgnored private let client: APIClient
    @ObservationIgnored private var inFlight: Task<Void, Never>?

    init(client: APIClient) {
        self.client = client
    }

    /// Starts a check, cancelling one still in flight so only the newest result is ever shown.
    @discardableResult
    func check() -> Task<Void, Never> {
        inFlight?.cancel()
        state = .checking
        let task = Task {
            let result: State
            do {
                _ = try await client.data(.get, "/health/live")
                result = .ok
            } catch is CancellationError {
                return  // a newer check owns the state
            } catch let error as APIError {
                result = .failed(error)
            } catch {
                // Outside APIClient's contract (APIError or CancellationError). Loud in Debug; in
                // Release show the generic failure rather than "Checking…" forever.
                assertionFailure("Unexpected health check error: \(error)")
                result = .failed(.decoding)
            }
            if !Task.isCancelled { state = result }
        }
        inFlight = task
        return task
    }
}
