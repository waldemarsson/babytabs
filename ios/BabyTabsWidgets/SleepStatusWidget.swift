import AppIntents
import BabyTabsCore
import SwiftUI
import WidgetKit

/// Dark palette matching `Theme.Colors` and `SleepColors` without red or warning accents.
enum SleepWidgetColors {
    static let sleep = SleepColors.sleep
    static let surface = Color(red: 0x1e / 255, green: 0x21 / 255, blue: 0x24 / 255)
    static let onFill = SleepColors.surface
}

struct SleepWidgetEntry: TimelineEntry {
    let date: Date
    let content: SleepWidgetContent
    let language: String

    var copy: SleepWidgetCopy { SleepWidgetCopy(language: language) }
}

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
            SleepWidgetBabyInput(id: $0.id, name: $0.name, birthDate: $0.birthDate, dueDate: $0.dueDate, sleeps: [])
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
                overrides: profile.planOverrides(for: baby.id),
                sleeps: sleeps,
                activeSleepEventId: activeEventId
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
            todaySleepMinutes: 250,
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

struct SleepStatusWidgetView: View {
    let entry: SleepWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var copy: SleepWidgetCopy { entry.copy }

    private var deepLink: URL? {
        if case .ready(let snapshot) = entry.content {
            return SleepLiveActivityDeepLink.url(babyId: snapshot.babyId)
        }
        return nil
    }

    private var isFullColor: Bool { renderingMode == .fullColor }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularView
            case .accessoryRectangular:
                rectangularView
            case .accessoryInline:
                inlineView
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .widgetURL(deepLink)
        .containerBackground(for: .widget) {
            SleepWidgetColors.surface
        }
    }

    // MARK: Lock Screen Accessory Families

    @ViewBuilder
    private var circularView: some View {
        switch entry.content {
        case .ready(let snapshot):
            if let track = snapshot.track {
                Gauge(value: track.nowFraction, in: 0...1) {
                    Image(systemName: copy.statusIcon(snapshot.status))
                } currentValueLabel: {
                    Text(copy.circularValue(snapshot))
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(SleepWidgetColors.sleep)
                .widgetAccentable()
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: copy.statusIcon(snapshot.status))
                            .font(.system(size: 13, weight: .semibold))
                            .widgetAccentable()
                        Text(copy.circularValue(snapshot))
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                    }
                }
            }
        case .sleepTrackingOff:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "moon.zzz")
                    .font(.system(size: 18))
            }
        case .needsSetup:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "moon.stars")
                    .font(.system(size: 18))
            }
        }
    }

    @ViewBuilder
    private var rectangularView: some View {
        switch entry.content {
        case .ready(let snapshot):
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: copy.statusIcon(snapshot.status))
                        .font(.caption2.weight(.semibold))
                        .widgetAccentable()
                    Text(rectangularHeader(snapshot))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if let window = snapshot.window {
                    Text(SleepWidgetCopy.timeWindow(window, in: snapshot.timeZone))
                        .font(.headline.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    Text(copy.statusHeadline(snapshot, compact: true))
                        .font(.headline.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if let detail = rectangularDetail(snapshot) {
                    Text(detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .sleepTrackingOff(let babyName):
            VStack(alignment: .leading, spacing: 2) {
                Text(babyName).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                Text(copy.sleepTrackingOff).font(.caption.weight(.semibold)).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .needsSetup:
            Text(copy.openApp).font(.caption.weight(.semibold)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var inlineView: some View {
        switch entry.content {
        case .ready(let snapshot):
            Label {
                Text(copy.inlineText(snapshot))
            } icon: {
                Image(systemName: copy.statusIcon(snapshot.status))
            }
        case .sleepTrackingOff:
            Label {
                Text(copy.sleepTrackingOff)
            } icon: {
                Image(systemName: "moon.zzz")
            }
        case .needsSetup:
            Label {
                Text(copy.openApp)
            } icon: {
                Image(systemName: "moon.stars")
            }
        }
    }

    // MARK: Home Screen & StandBy Families

    @ViewBuilder
    private var smallView: some View {
        switch entry.content {
        case .ready(let snapshot):
            VStack(alignment: .leading, spacing: showsBackground ? 6 : 8) {
                HStack(spacing: 6) {
                    Image(systemName: copy.statusIcon(snapshot.status))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isFullColor ? SleepWidgetColors.sleep : .primary)
                        .widgetAccentable()
                    Text(snapshot.babyName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }

                Text(copy.statusHeadline(snapshot))
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let since = snapshot.noSleepSince {
                    Text(copy.noSleepLoggedSince(since, in: snapshot.timeZone))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                } else if let target = snapshot.target, let window = snapshot.window, let phase = snapshot.phase {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(copy.targetTitle(target)) \(SleepWidgetCopy.timeWindow(window, in: snapshot.timeZone))")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary.opacity(0.9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(copy.phaseLabel(phase, window: window, now: snapshot.date))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }

                Spacer(minLength: 2)

                toggleButton(snapshot, compact: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(showsBackground ? 0 : 4)
        case .sleepTrackingOff(let babyName):
            statusMessageView(icon: "moon.zzz", title: copy.sleepTrackingOff, subtitle: babyName)
        case .needsSetup:
            statusMessageView(icon: "moon.stars", title: copy.openApp, subtitle: nil)
        }
    }

    @ViewBuilder
    private var mediumView: some View {
        switch entry.content {
        case .ready(let snapshot):
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: copy.statusIcon(snapshot.status))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isFullColor ? SleepWidgetColors.sleep : .primary)
                            .widgetAccentable()
                        Text(snapshot.babyName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Text(copy.statusHeadline(snapshot))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if let since = snapshot.noSleepSince {
                        Text(copy.noSleepLoggedSince(since, in: snapshot.timeZone))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    } else if let target = snapshot.target, let window = snapshot.window, let phase = snapshot.phase {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                "\(copy.targetTitle(target)) \(SleepWidgetCopy.timeWindow(window, in: snapshot.timeZone))"
                            )
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary.opacity(0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            Text(copy.phaseLabel(phase, window: window, now: snapshot.date))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }

                    if let track = snapshot.track {
                        SleepWidgetProgressBar(track: track, isFullColor: isFullColor)
                            .padding(.top, 2)
                    }

                    Spacer(minLength: 0)

                    if snapshot.todaySleepMinutes > 0 {
                        Text(copy.todayTotal(snapshot.todaySleepMinutes))
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                toggleButton(snapshot, compact: false)
                    .frame(width: 108)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(showsBackground ? 0 : 4)
        case .sleepTrackingOff(let babyName):
            statusMessageView(icon: "moon.zzz", title: copy.sleepTrackingOff, subtitle: babyName)
        case .needsSetup:
            statusMessageView(icon: "moon.stars", title: copy.openApp, subtitle: nil)
        }
    }

    private func toggleButton(_ snapshot: SleepWidgetSnapshot, compact: Bool) -> some View {
        Button(intent: ToggleSleepWidgetIntent(babyId: snapshot.babyId, stopEventId: snapshot.stopEventId)) {
            Group {
                if compact {
                    Text(copy.actionTitle(isAsleep: snapshot.isAsleep))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: snapshot.isAsleep ? "sun.max.fill" : "moon.zzz.fill")
                            .font(.system(size: 18, weight: .semibold))
                        Text(copy.actionTitle(isAsleep: snapshot.isAsleep))
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 8)
                }
            }
            .foregroundStyle(isFullColor ? SleepWidgetColors.onFill : .primary)
            .background {
                if isFullColor {
                    RoundedRectangle(cornerRadius: compact ? 999 : 16, style: .continuous)
                        .fill(SleepWidgetColors.sleep)
                } else {
                    RoundedRectangle(cornerRadius: compact ? 999 : 16, style: .continuous)
                        .fill(.primary.opacity(0.18))
                        .overlay {
                            RoundedRectangle(cornerRadius: compact ? 999 : 16, style: .continuous)
                                .strokeBorder(.primary.opacity(0.35), lineWidth: 1)
                        }
                }
            }
            .widgetAccentable()
        }
        .buttonStyle(.plain)
    }

    private func statusMessageView(icon: String, title: String, subtitle: String?) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(isFullColor ? SleepWidgetColors.sleep : .primary)
                .widgetAccentable()
            if let subtitle {
                Text(subtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rectangularHeader(_ snapshot: SleepWidgetSnapshot) -> String {
        let base: String
        if let target = snapshot.target {
            base = copy.targetTitle(target)
        } else if case .asleep = snapshot.status {
            base = copy.asleep
        } else if case .awake = snapshot.status {
            base = copy.awake
        } else {
            base = copy.notYet
        }
        return snapshot.showBabyName ? "\(snapshot.babyName) · \(base)" : base
    }

    private func rectangularDetail(_ snapshot: SleepWidgetSnapshot) -> String? {
        if let since = snapshot.noSleepSince {
            return copy.noSleepLoggedSince(since, in: snapshot.timeZone)
        }
        guard let phase = snapshot.phase, let window = snapshot.window else {
            return nil
        }
        switch phase {
        case .beforeWindow:
            return copy.statusHeadline(snapshot, compact: true)
        case .windowOpen, .pastWindow:
            return copy.phaseLabel(phase, window: window, now: snapshot.date)
        }
    }
}

/// Calm linear progress bar with the predicted window band highlighted.
private struct SleepWidgetProgressBar: View {
    let track: SleepTrack
    let isFullColor: Bool

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let windowX = width * track.windowStartFraction
            let windowWidth = max(4, width * (1 - track.windowStartFraction))
            let doneWidth = max(0, width * track.nowFraction)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.primary.opacity(0.14))
                Capsule()
                    .fill((isFullColor ? SleepWidgetColors.sleep : .primary).opacity(0.35))
                    .frame(width: windowWidth)
                    .offset(x: windowX)
                Capsule()
                    .fill(isFullColor ? SleepWidgetColors.sleep : .primary)
                    .frame(width: doneWidth)
                    .widgetAccentable()
            }
        }
        .frame(height: 6)
    }
}
