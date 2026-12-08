import Foundation
import Observation

/// One caregiver mark against one leap.
nonisolated struct LeapMarkRecord: Decodable, Sendable, Equatable {
    let leapNumber: Int
    let mark: LeapMark
    let markedAt: Date
    let markedByName: String?
}

/// The Development screen's state for one baby: its profile (due date) and caregiver leap marks.
@Observable
final class DevelopmentStore {
    enum Content: Equatable {
        case loading
        case loaded
        case failed(FlowError)
    }

    private(set) var content = Content.loading
    private(set) var baby: Baby?
    private(set) var records: [LeapMarkRecord] = []
    /// The leap whose mark change is running; every action is disabled meanwhile.
    private(set) var pendingLeap: Int?
    /// The last mark change failed: `leaps.actions.saveError`.
    private(set) var markFailed = false

    @ObservationIgnored let session: AppSession
    @ObservationIgnored let babyId: UUID
    @ObservationIgnored private let clock: @Sendable () -> Date

    init(session: AppSession, babyId: UUID, clock: @escaping @Sendable () -> Date = Date.init) {
        self.session = session
        self.babyId = babyId
        self.clock = clock
    }

    /// Both catalogues resolved for today in Stockholm, from the due date when there is one.
    var overview: DevelopmentOverview? {
        guard let baby else { return nil }
        let origin = LeapSchedule.origin(birthDate: baby.birthDate, dueDate: baby.dueDate)
        let today = AppTimeZone.appDateString(at: clock())
        return DevelopmentOverview(
            notes: DevelopmentNotes.buildStates(origin: origin, today: today),
            leaps: LeapSchedule.buildStates(origin: origin, marks: marks, today: today)
        )
    }

    var marks: [Int: LeapMark] {
        Dictionary(records.map { ($0.leapNumber, $0.mark) }) { _, last in last }
    }

    func markedByName(_ leapNumber: Int) -> String? {
        records.first { $0.leapNumber == leapNumber }?.markedByName
    }

    /// On open and on every return (Edit baby may have changed the due date). A failed first load
    /// shows its error; a failed reload keeps what is on screen.
    func load() async {
        do throws(FlowError) {
            let baby = try await session.baby(id: babyId)
            let records = try await session.leapMarks(babyId: babyId)
            self.baby = baby
            self.records = records
            content = .loaded
        } catch {
            if content != .loaded { content = .failed(error) }
        }
    }

    /// Unmarked → in progress → completed → cleared, then re-reads the marks (PWA `cycleMark`).
    func cycle(_ leap: LeapState) async {
        guard pendingLeap == nil else { return }
        pendingLeap = leap.number
        markFailed = false
        do throws(FlowError) {
            if let mark = Self.nextMark(after: leap.status) {
                try await session.setLeapMark(babyId: babyId, leapNumber: leap.number, mark: mark)
            } else {
                try await session.clearLeapMark(babyId: babyId, leapNumber: leap.number)
            }
            records = try await session.leapMarks(babyId: babyId)
        } catch {
            markFailed = error.message != nil
        }
        pendingLeap = nil
    }

    /// The mark the action sets next; nil means clear it.
    nonisolated static func nextMark(after status: LeapStatus) -> LeapMark? {
        switch status {
        case .inProgress: .completed
        case .completed: nil
        case .upcoming, .ongoing, .past: .inProgress
        }
    }
}
