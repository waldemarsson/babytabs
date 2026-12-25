#if DEBUG
import BabyTabsCore
import SwiftUI
import WidgetKit

/// Debug-only gallery rendered under `-babytabs-preview-widgets` so `WidgetScreenshots` captures
/// every `SleepStatusWidget` family and StandBy rendering using the exact production view and the
/// compiled `BabyTabsWidgets.appex` string tables.
struct SleepWidgetPreviewGallery: View {
    let language: String

    private var widgetsBundle: Bundle {
        Bundle.main.builtInPlugInsURL.flatMap { Bundle(url: $0.appending(path: "BabyTabsWidgets.appex")) } ?? .main
    }

    private var zone: TimeZone { AppTimeZone.defaultZone }

    private var now: Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 13, minute: 45))!
    }

    private var day: BabyDay { BabyDay(date: "2026-12-11", start: now.addingTimeInterval(-(18 * 60 + 15) * 60)) }

    private var unloggedNight: BabyDay {
        BabyDay(date: "2026-12-11", start: now.addingTimeInterval(-(15 * 60 + 45) * 60), hasBedtime: false)
    }

    private func entry(_ content: SleepWidgetContent) -> SleepWidgetEntry {
        SleepWidgetEntry(date: now, content: content, language: language, bundle: widgetsBundle)
    }

    private var awakeEntry: SleepWidgetEntry {
        let awakeSince = now.addingTimeInterval(-100 * 60)
        let window = PredictedTimeWindow(
            windowStart: now.addingTimeInterval(30 * 60),
            pointEstimate: now.addingTimeInterval(45 * 60),
            windowEnd: now.addingTimeInterval(60 * 60))
        let track = SleepTrack(
            start: awakeSince, now: now, windowStart: window.windowStart, windowEnd: window.windowEnd,
            target: .nap, asleep: false)
        return entry(
            .ready(
                SleepWidgetSnapshot(
                    babyId: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    babyName: "Freja",
                    showBabyName: false,
                    status: .awake(since: awakeSince, isNightWaking: false),
                    showsNapPrediction: true,
                    target: .nap,
                    window: window,
                    phase: .beforeWindow,
                    track: track,
                    noSleepSince: nil,
                    day: day, daySleepMinutes: 735,
                    timeZone: zone,
                    date: now)))
    }

    private var asleepEntry: SleepWidgetEntry {
        let start = now.addingTimeInterval(-38 * 60)
        let window = PredictedTimeWindow(
            windowStart: now.addingTimeInterval(20 * 60),
            pointEstimate: now.addingTimeInterval(35 * 60),
            windowEnd: now.addingTimeInterval(50 * 60))
        let track = SleepTrack(
            start: start, now: now, windowStart: window.windowStart, windowEnd: window.windowEnd,
            target: .wake, asleep: true)
        return entry(
            .ready(
                SleepWidgetSnapshot(
                    babyId: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    babyName: "Freja",
                    showBabyName: true,
                    status: .asleep(
                        eventId: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                        startedAt: start, kind: .nap),
                    showsNapPrediction: true,
                    target: .wake,
                    window: window,
                    phase: .beforeWindow,
                    track: track,
                    noSleepSince: nil,
                    day: unloggedNight, daySleepMinutes: 75,
                    timeZone: zone,
                    date: now)))
    }

    private var pastWindowEntry: SleepWidgetEntry {
        let awakeSince = now.addingTimeInterval(-185 * 60)
        let window = PredictedTimeWindow(
            windowStart: now.addingTimeInterval(-45 * 60),
            pointEstimate: now.addingTimeInterval(-30 * 60),
            windowEnd: now.addingTimeInterval(-15 * 60))
        let track = SleepTrack(
            start: awakeSince, now: now, windowStart: window.windowStart, windowEnd: window.windowEnd,
            target: .nap, asleep: false)
        return entry(
            .ready(
                SleepWidgetSnapshot(
                    babyId: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    babyName: "Freja",
                    showBabyName: false,
                    status: .awake(since: awakeSince, isNightWaking: false),
                    showsNapPrediction: true,
                    target: .nap,
                    window: window,
                    phase: .pastWindow,
                    track: track,
                    noSleepSince: nil,
                    day: day, daySleepMinutes: 735,
                    timeZone: zone,
                    date: now)))
    }

    private var noSleepSinceEntry: SleepWidgetEntry {
        let awakeSince = now.addingTimeInterval(-250 * 60)
        return entry(
            .ready(
                SleepWidgetSnapshot(
                    babyId: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    babyName: "Freja",
                    showBabyName: false,
                    status: .awake(since: awakeSince, isNightWaking: false),
                    showsNapPrediction: true,
                    target: nil,
                    window: nil,
                    phase: nil,
                    track: nil,
                    noSleepSince: awakeSince,
                    day: day, daySleepMinutes: 735,
                    timeZone: zone,
                    date: now)))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("SleepStatusWidget · \(language.uppercased())")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.7))

                // Inline & Lock Screen accessory families
                VStack(spacing: 10) {
                    SleepStatusWidgetView(entry: awakeEntry, previewFamily: .accessoryInline, previewVibrant: true)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                    SleepStatusWidgetView(entry: asleepEntry, previewFamily: .accessoryInline, previewVibrant: true)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)

                    HStack(spacing: 16) {
                        SleepStatusWidgetView(
                            entry: asleepEntry, previewFamily: .accessoryCircular, previewVibrant: true
                        )
                        .frame(width: 68, height: 68)
                        SleepStatusWidgetView(
                            entry: awakeEntry, previewFamily: .accessoryRectangular, previewVibrant: true
                        )
                        .frame(width: 170, height: 68)
                        .padding(.horizontal, 6)
                    }
                    .foregroundStyle(.white)
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 18))

                // Small (Home Screen) + StandBy (no container background, vibrant)
                HStack(spacing: 12) {
                    card(width: 158, height: 158, bg: Theme.Colors.surface) {
                        SleepStatusWidgetView(entry: awakeEntry, previewFamily: .systemSmall)
                    }
                    card(width: 158, height: 158, bg: .black) {
                        SleepStatusWidgetView(
                            entry: asleepEntry,
                            previewFamily: .systemSmall,
                            previewShowsBackground: false,
                            previewVibrant: true
                        )
                        .foregroundStyle(.white)
                    }
                }

                // Medium: Awake + Asleep
                card(width: 328, height: 158, bg: Theme.Colors.surface) {
                    SleepStatusWidgetView(entry: awakeEntry, previewFamily: .systemMedium)
                }
                card(width: 328, height: 158, bg: Theme.Colors.surface) {
                    SleepStatusWidgetView(entry: asleepEntry, previewFamily: .systemMedium)
                }

                // Calm edge states: Past typical window & No sleep logged since
                HStack(spacing: 12) {
                    card(width: 158, height: 158, bg: Theme.Colors.surface) {
                        SleepStatusWidgetView(entry: pastWindowEntry, previewFamily: .systemSmall)
                    }
                    card(width: 158, height: 158, bg: Theme.Colors.surface) {
                        SleepStatusWidgetView(entry: noSleepSinceEntry, previewFamily: .systemSmall)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("widgetEdgeRow")
            }
            .padding(16)
        }
        .background(Color(red: 0x10 / 255, green: 0x12 / 255, blue: 0x14 / 255))
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("widgetPreviewGallery")
    }

    private func card<Content: View>(
        width: CGFloat, height: CGFloat, bg: Color, @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(14)
            .frame(width: width, height: height)
            .background(bg, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            }
    }
}
#endif
