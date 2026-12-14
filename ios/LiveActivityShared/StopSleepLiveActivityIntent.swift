import AppIntents
import Foundation

/// The Live Activity's Stop sleep button (SWF-73). A `LiveActivityIntent` runs in the app's process,
/// launched in the background if needed, where `AppDelegate` sets `handler` before it can run.
struct StopSleepLiveActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop sleep"
    static let isDiscoverable = false

    @Parameter(title: "Sleep") var eventId: String

    init() {}

    init(eventId: String) {
        self.eventId = eventId
    }

    /// Stops the sleep, ends its activity and syncs; `nil` in the widget extension.
    @MainActor static var handler: (@MainActor (String) async -> Void)?

    func perform() async throws -> some IntentResult {
        await Self.stop(eventId)
        return .result()
    }

    @MainActor private static func stop(_ eventId: String) async {
        await handler?(eventId)
    }
}
