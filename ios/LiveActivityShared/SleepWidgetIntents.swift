import ActivityKit
import AppIntents
import BabyTabsCore
import Foundation
import WidgetKit

/// Executes widget sleep start/stop actions and multi-baby entity lookups against the shared App Group
/// store. Parameterized so unit tests exercise the real write, idempotency, and fallback logic in memory.
enum SleepWidgetActions {
    enum ToggleResult: Equatable {
        case started(UUID)
        case stopped(UUID)
        case noOp
        case failed
    }

    @discardableResult
    static func toggle(
        babyId: String,
        stopEventId: String?,
        store: LocalStore,
        defaults: UserDefaults,
        endLiveActivity: (UUID) async -> Void,
        postNotification: () -> Void,
        reload: () -> Void
    ) async -> ToggleResult {
        defer { reload() }

        let result: ToggleResult
        if let stopRaw = stopEventId {
            guard let eventUUID = UUID(uuidString: stopRaw) else { return .failed }
            do {
                _ = try store.stopSleep(eventId: eventUUID)
                SharedStorage.enqueueWidgetPendingSync(eventId: eventUUID, defaults: defaults)
                await endLiveActivity(eventUUID)
                postNotification()
                result = .stopped(eventUUID)
            } catch LocalStoreError.conflict(.sleepAlreadyStopped), LocalStoreError.notFound {
                await endLiveActivity(eventUUID)
                result = .noOp
            } catch {
                result = .failed
            }
        } else {
            guard let babyUUID = UUID(uuidString: babyId) else { return .failed }
            do {
                let response = try store.startSleep(babyId: babyUUID)
                guard let eventUUID = UUID(uuidString: response.id) else { return .failed }
                SharedStorage.enqueueWidgetPendingSync(eventId: eventUUID, defaults: defaults)
                postNotification()
                result = .started(eventUUID)
            } catch LocalStoreError.conflict(.activeSleepExists), LocalStoreError.notFound {
                result = .noOp
            } catch {
                result = .failed
            }
        }
        return result
    }

    static func endMatchingLiveActivity(eventId: UUID) async {
        for activity in Activity<SleepActivityAttributes>.activities
        where UUID(uuidString: activity.attributes.eventId) == eventId {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func reloadSleepWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStorage.sleepWidgetKind)
    }

    static func suggestedBabies(store: LocalStore?) -> [WidgetBabyEntity] {
        var items: [WidgetBabyEntity] = [.followSelected]
        if let household = try? store?.household() {
            items += household.babies.map { WidgetBabyEntity(id: $0.id.uuidString, name: $0.name) }
        }
        return items
    }

    static func babies(for identifiers: [String], store: LocalStore?) -> [WidgetBabyEntity] {
        let householdBabies = (try? store?.household()?.babies) ?? []
        return identifiers.compactMap { identifier in
            if identifier == WidgetBabyEntity.followSelectedID {
                return .followSelected
            }
            guard let uuid = UUID(uuidString: identifier),
                let baby = householdBabies.first(where: { $0.id == uuid })
            else { return nil }
            return WidgetBabyEntity(id: baby.id.uuidString, name: baby.name)
        }
    }

    static func openWidgetLocalStore(defaults: UserDefaults) -> LocalStore? {
        let profile = LocalProfileStore(defaults: defaults)
        AppTimeZone.followsDevice = profile.followsDeviceTimeZone
        guard case .success(let container) = SharedStorage.openWidgetStore(groupContainer: AppGroup.containerURL) else {
            return nil
        }
        return LocalStore(container: container, profile: profile)
    }
}

/// Interactive Start / Stop sleep button on Home Screen and StandBy widgets (SWF-75 D2).
/// Deliberately a standard `AppIntent` (not `LiveActivityIntent`) so WidgetKit executes it directly
/// in the widget extension process for immediate response.
struct ToggleSleepWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle sleep"
    static let isDiscoverable = false

    @Parameter(title: "Baby") var babyId: String
    @Parameter(title: "Sleep") var stopEventId: String?

    init() {}

    init(babyId: UUID, stopEventId: UUID? = nil) {
        self.babyId = babyId.uuidString
        self.stopEventId = stopEventId?.uuidString
    }

    func perform() async throws -> some IntentResult {
        await Self.run(babyId: babyId, stopEventId: stopEventId)
        return .result()
    }

    @MainActor private static func run(babyId: String, stopEventId: String?) async {
        let defaults = SharedStorage.widgetDefaults()
        guard let store = SleepWidgetActions.openWidgetLocalStore(defaults: defaults) else {
            SleepWidgetActions.reloadSleepWidgets()
            return
        }
        _ = await SleepWidgetActions.toggle(
            babyId: babyId,
            stopEventId: stopEventId,
            store: store,
            defaults: defaults,
            endLiveActivity: { await SleepWidgetActions.endMatchingLiveActivity(eventId: $0) },
            postNotification: { SharedStorage.postWidgetWriteNotification() },
            reload: { SleepWidgetActions.reloadSleepWidgets() }
        )
    }
}

/// Baby picker item for `SleepWidgetConfigurationIntent`.
struct WidgetBabyEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Baby")
    static let defaultQuery = WidgetBabyEntityQuery()
    static let followSelectedID = "follow-selected"

    static var followSelected: WidgetBabyEntity {
        WidgetBabyEntity(id: followSelectedID, name: String(localized: "Follow selected baby"))
    }

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    /// `nil` means "follow the currently selected baby in BabyTabs".
    var babyUUID: UUID? {
        id == Self.followSelectedID ? nil : UUID(uuidString: id)
    }
}

struct WidgetBabyEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetBabyEntity] {
        await Self.loadEntities(for: identifiers)
    }

    func suggestedEntities() async throws -> [WidgetBabyEntity] {
        await Self.loadSuggested()
    }

    func defaultResult() async -> WidgetBabyEntity? {
        .followSelected
    }

    @MainActor private static func loadEntities(for identifiers: [String]) -> [WidgetBabyEntity] {
        let store = SleepWidgetActions.openWidgetLocalStore(defaults: SharedStorage.widgetDefaults())
        return SleepWidgetActions.babies(for: identifiers, store: store)
    }

    @MainActor private static func loadSuggested() -> [WidgetBabyEntity] {
        let store = SleepWidgetActions.openWidgetLocalStore(defaults: SharedStorage.widgetDefaults())
        return SleepWidgetActions.suggestedBabies(store: store)
    }
}

/// Multi-baby configuration for `SleepStatusWidget` (SWF-75 D1).
struct SleepWidgetConfigurationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Sleep status"
    static let description = IntentDescription(
        "Shows current sleep status, next predicted nap window, and quick sleep toggle.")

    @Parameter(title: "Baby") var baby: WidgetBabyEntity?

    init() {}

    init(baby: WidgetBabyEntity?) {
        self.baby = baby
    }
}
