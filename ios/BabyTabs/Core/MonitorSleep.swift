import BabyTabsCore
import Foundation
import Observation

/// Start/End sleep in the baby monitor (SWF-156): for the monitored baby, whichever one Today shows.
@Observable
final class MonitorSleep {
    let babyId: UUID
    private(set) var running: SleepSummary?
    private(set) var pending = false
    private(set) var error: FlowError?

    @ObservationIgnored private let session: AppSession

    init(session: AppSession, babyId: UUID) {
        self.session = session
        self.babyId = babyId
        reload()
    }

    /// Another iPhone, Today or a widget may have started or stopped it.
    func reload() { running = session.runningSleep(babyId: babyId) }

    func toggle() async {
        guard !pending else { return }
        pending = true
        error = nil
        do throws(FlowError) {
            if let id = running?.eventId {
                _ = try await session.stopSleep(eventId: id)
            } else {
                _ = try await session.startSleep(babyId: babyId)
            }
        } catch {
            self.error = error
        }
        reload()
        pending = false
    }
}
