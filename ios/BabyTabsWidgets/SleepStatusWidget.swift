import AppIntents
import BabyTabsCore
import SwiftUI
import WidgetKit

struct SleepWidgetTimelineProvider: AppIntentTimelineProvider {
    typealias Entry = SleepWidgetEntry
    typealias Intent = SleepWidgetConfigurationIntent

    func placeholder(in context: Context) -> SleepWidgetEntry {
        let language = Self.currentLanguage()
        return SleepWidgetEntry(
            date: .now,
            content: .ready(Self.previewSnapshot(now: .now, zone: Self.currentZone())),
            language: language
        )
    }

    func snapshot(for configuration: SleepWidgetConfigurationIntent, in context: Context) async -> SleepWidgetEntry {
        let defaults = SharedStorage.widgetDefaults()
        let profile = LocalProfileStore(defaults: defaults)
        let zone = AppTimeZone.resolve(followsDevice: profile.followsDeviceTimeZone, device: .current)
        let language = profile.language.code
        let now = Date.now
        let entries = Self.loadEntries(
            configuredBabyId: configuration.baby?.babyUUID,
            defaults: defaults,
            profile: profile,
            now: now,
            zone: zone
        )
        if let first = entries.first {
            if case .needsSetup = first.content, context.isPreview {
                return SleepWidgetEntry(
                    date: now, content: .ready(Self.previewSnapshot(now: now, zone: zone)), language: language)
            }
            return SleepWidgetEntry(date: first.date, content: first.content, language: language)
        }
        return SleepWidgetEntry(
            date: now,
            content: context.isPreview ? .ready(Self.previewSnapshot(now: now, zone: zone)) : .needsSetup,
            language: language
        )
    }

    func timeline(for configuration: SleepWidgetConfigurationIntent, in context: Context) async -> Timeline<
        SleepWidgetEntry
    > {
        let defaults = SharedStorage.widgetDefaults()
        let profile = LocalProfileStore(defaults: defaults)
        let zone = AppTimeZone.resolve(followsDevice: profile.followsDeviceTimeZone, device: .current)
        let language = profile.language.code
        let now = Date.now

        guard
            let entries = Self.loadEntriesIfAvailable(
                configuredBabyId: configuration.baby?.babyUUID,
                defaults: defaults,
                profile: profile,
                now: now,
                zone: zone
            )
        else {
            let fallback = SleepWidgetEntry(date: now, content: .needsSetup, language: language)
            return Timeline(entries: [fallback], policy: .after(now.addingTimeInterval(15 * 60)))
        }
        let mapped = entries.map { SleepWidgetEntry(date: $0.date, content: $0.content, language: language) }
        return Timeline(entries: mapped, policy: .atEnd)
    }

    private static func currentLanguage() -> String {
        LanguageSetting(defaults: SharedStorage.widgetDefaults()).code
    }

    private static func currentZone() -> TimeZone {
        let profile = LocalProfileStore(defaults: SharedStorage.widgetDefaults())
        return AppTimeZone.resolve(followsDevice: profile.followsDeviceTimeZone, device: .current)
    }

    private static func loadEntries(
        configuredBabyId: UUID?,
        defaults: UserDefaults,
        profile: LocalProfileStore,
        now: Date,
        zone: TimeZone
    ) -> [SleepWidgetTimelineEntry] {
        loadEntriesIfAvailable(
            configuredBabyId: configuredBabyId, defaults: defaults, profile: profile, now: now, zone: zone)
            ?? [SleepWidgetTimelineEntry(date: now, content: .needsSetup)]
    }

    private static func loadEntriesIfAvailable(
        configuredBabyId: UUID?,
        defaults: UserDefaults,
        profile: LocalProfileStore,
        now: Date,
        zone: TimeZone
    ) -> [SleepWidgetTimelineEntry]? {
        AppTimeZone.followsDevice = profile.followsDeviceTimeZone
        guard case .success(let container) = SharedStorage.openWidgetStore(groupContainer: AppGroup.containerURL)
        else { return nil }
        let store = LocalStore(container: container, profile: profile, now: { now })
        guard let household = try? store.household() else {
            return [SleepWidgetTimelineEntry(date: now, content: .needsSetup)]
        }

        let selectedBabyId = defaults.string(forKey: SharedStorage.selectedBabyKey).flatMap(UUID.init(uuidString:))
        let tracksSleep = TodayRules.tracks(household.preferences, .sleep)

        // Build lightweight baby inputs first so we only fetch 60-day sleep logs for the resolved baby.
        let lightweight = household.babies.map {
            SleepWidgetBabyInput(
                id: $0.id, name: $0.name, birthDate: $0.birthDate, dueDate: $0.dueDate, sleeps: [],
                nightWindow: $0.nightWindow)
        }
        guard
            let resolved = SleepWidgetTimelineBuilder.resolveBaby(
                babies: lightweight, configuredBabyId: configuredBabyId, selectedBabyId: selectedBabyId)
        else {
            return [SleepWidgetTimelineEntry(date: now, content: .needsSetup)]
        }
        guard tracksSleep else {
            return [SleepWidgetTimelineEntry(date: now, content: .sleepTrackingOff(babyName: resolved.baby.name))]
        }

        let sleeps = (try? store.sleepIntervalsForPrediction(babyId: resolved.baby.id, asOf: now)) ?? []
        let activeEventId = (try? store.today(babyId: resolved.baby.id))?.lastSleep.flatMap { sleep -> UUID? in
            sleep.isActive ? sleep.eventId.flatMap(UUID.init(uuidString:)) : nil
        }
        let populated = lightweight.map { baby -> SleepWidgetBabyInput in
            guard baby.id == resolved.baby.id else { return baby }
            return SleepWidgetBabyInput(
                id: baby.id,
                name: baby.name,
                birthDate: baby.birthDate,
                dueDate: baby.dueDate,
                overrides: profile.planOverrides(for: baby.id, nightWindow: baby.nightWindow),
                sleeps: sleeps,
                activeSleepEventId: activeEventId,
                nightWindow: baby.nightWindow
            )
        }
        return SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: tracksSleep,
            babies: populated,
            configuredBabyId: configuredBabyId,
            selectedBabyId: selectedBabyId,
            showsNapPrediction: profile.showsNapPrediction,
            now: now,
            zone: zone
        )
    }

    static func previewSnapshot(now: Date, zone: TimeZone) -> SleepWidgetSnapshot {
        let start = now.addingTimeInterval(-38 * 60)
        let wakeStart = now.addingTimeInterval(20 * 60)
        let wakePoint = now.addingTimeInterval(35 * 60)
        let wakeEnd = now.addingTimeInterval(50 * 60)
        let window = PredictedTimeWindow(windowStart: wakeStart, pointEstimate: wakePoint, windowEnd: wakeEnd)
        let track = SleepTrack(
            start: start, now: now, windowStart: wakeStart, windowEnd: wakeEnd, target: .wake, asleep: true)
        return SleepWidgetSnapshot(
            babyId: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            babyName: "Freja",
            showBabyName: false,
            status: .asleep(
                eventId: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                startedAt: start,
                kind: .nap
            ),
            showsNapPrediction: true,
            target: .wake,
            window: window,
            phase: .beforeWindow,
            track: track,
            noSleepSince: nil,
            day: BabyDay(
                date: AppTimeZone.appDateString(at: now, in: zone), start: now.addingTimeInterval(-18 * 3600)),
            daySleepMinutes: 735,
            timeZone: zone,
            date: now
        )
    }
}

/// Configurable Home Screen, Lock Screen, and StandBy sleep status widget (SWF-75).
struct SleepStatusWidget: Widget {
    static let kind = SharedStorage.sleepWidgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: SleepWidgetConfigurationIntent.self,
            provider: SleepWidgetTimelineProvider()
        ) { entry in
            SleepStatusWidgetView(entry: entry)
        }
        .configurationDisplayName("Sleep status")
        .description("Shows current sleep status, next predicted nap window, and quick sleep toggle.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
            .systemSmall,
            .systemMedium,
        ])
    }
}
