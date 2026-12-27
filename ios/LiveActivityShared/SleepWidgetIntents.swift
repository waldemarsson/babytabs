import AppIntents
import BabyTabsCore
import Foundation

/// The widget's baby lookups against the shared App Group store. Parameterized so unit tests run them in
/// memory.
enum SleepWidgetActions {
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

/// Start / Stop sleep on Home Screen and StandBy widgets (SWF-75). Runs in the app's process, launched
/// in the background if needed: only there can the Lock Screen card be ended and the change sent to the
/// other caregiver (SWF-169 D1). Not a `LiveActivityIntent`: after one, iOS waits 3 s for the app to
/// start a Live Activity before the widget may redraw.
struct ToggleSleepWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle sleep"
    static let isDiscoverable = false
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Baby") var babyId: String
    @Parameter(title: "Sleep") var stopEventId: String?

    init() {}

    init(babyId: UUID, stopEventId: UUID? = nil) {
        self.babyId = babyId.uuidString
        self.stopEventId = stopEventId?.uuidString
    }

    /// Set by `AppDelegate`, like `StopSleepLiveActivityIntent.handler`; `nil` in the widget extension.
    @MainActor static var handler: (@MainActor (_ babyId: String, _ stopEventId: String?) async -> Void)?

    func perform() async throws -> some IntentResult {
        await Self.toggle(babyId: babyId, stopEventId: stopEventId)
        return .result()
    }

    @MainActor private static func toggle(babyId: String, stopEventId: String?) async {
        await handler?(babyId, stopEventId)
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
