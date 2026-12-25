import BabyTabsCore
import Foundation

/// Resolves widget copy from `BabyTabsWidgets.appex`'s explicit `en`/`sv` String Catalog using
/// BabyTabs' in-app `babytabs-locale` setting (default `"sv"`, matching `LanguageSetting`, SWF-75 D6).
nonisolated struct SleepWidgetCopy: Sendable {
    let language: String
    private let bundle: Bundle

    init(language: String, bundle: Bundle = .main) {
        let resolved = LanguageSetting.supported.contains(language) ? language : "sv"
        self.language = resolved
        self.bundle = bundle.path(forResource: resolved, ofType: "lproj").flatMap(Bundle.init(path:)) ?? bundle
    }

    private func t(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }

    // MARK: Formatting

    /// "1h 40m" / "38 min" / "2h" (matches `TodayFormat.duration`).
    func duration(_ interval: TimeInterval) -> String {
        let total = max(0, Int((interval / 60).rounded()))
        let hours = total / 60
        let minutes = total % 60
        if hours == 0 { return t("\(minutes) min") }
        if minutes == 0 { return t("\(hours)h") }
        return t("\(hours)h \(String(format: "%02d", minutes))m")
    }

    /// "1h 40m" / "38m" / "2h" (for compact Lock Screen accessory surfaces).
    func compactDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int((interval / 60).rounded()))
        let hours = total / 60
        let minutes = total % 60
        if hours == 0 { return "\(minutes)m" }
        if minutes == 0 { return "\(hours)h" }
        return "\(hours)h \(minutes)m"
    }

    static func clockTime(_ date: Date, in zone: TimeZone) -> String {
        let components = AppTimeZone.calendar(in: zone).dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    static func timeWindow(_ window: PredictedTimeWindow, in zone: TimeZone) -> String {
        let from = clockTime(window.windowStart, in: zone)
        let to = clockTime(window.windowEnd, in: zone)
        return from == to ? from : "\(from)–\(to)"
    }

    // MARK: Copy

    var asleep: String { t("Asleep") }
    var awake: String { t("Awake") }
    var notYet: String { t("Not yet") }
    var startSleep: String { t("Start sleep") }
    var stopSleep: String { t("Stop sleep") }
    var openApp: String { t("Open BabyTabs") }
    var sleepTrackingOff: String { t("Sleep tracking off") }

    func targetTitle(_ target: SleepWidgetTarget) -> String {
        switch target {
        case .nap: t("Next nap")
        case .bedtime: t("Bedtime")
        case .wake: t("Wake")
        }
    }

    func compactTargetTitle(_ target: SleepWidgetTarget) -> String {
        switch target {
        case .nap: t("Nap")
        case .bedtime: t("Bed")
        case .wake: t("Wake")
        }
    }

    func statusHeadline(_ snapshot: SleepWidgetSnapshot, compact: Bool = false) -> String {
        switch snapshot.status {
        case .asleep(_, let startedAt, _):
            let elapsed = snapshot.date.timeIntervalSince(startedAt)
            return "\(asleep) \(compact ? compactDuration(elapsed) : duration(elapsed))"
        case .awake(let since, _):
            let elapsed = snapshot.date.timeIntervalSince(since)
            return "\(awake) \(compact ? compactDuration(elapsed) : duration(elapsed))"
        case .notYet:
            return notYet
        }
    }

    func circularValue(_ snapshot: SleepWidgetSnapshot) -> String {
        switch snapshot.status {
        case .asleep(_, let startedAt, _):
            return compactDuration(snapshot.date.timeIntervalSince(startedAt))
        case .awake(let since, _):
            return compactDuration(snapshot.date.timeIntervalSince(since))
        case .notYet:
            return "—"
        }
    }

    func phaseLabel(_ phase: SleepWidgetPhase, window: PredictedTimeWindow, now: Date) -> String {
        switch phase {
        case .beforeWindow:
            return t("In \(duration(window.windowStart.timeIntervalSince(now)))")
                .replacingOccurrences(of: " ", with: "\u{00A0}")
        case .windowOpen:
            return t("Window open")
        case .pastWindow:
            return t("Past typical window")
        }
    }

    func noSleepLoggedSince(_ wake: Date, in zone: TimeZone) -> String {
        t("No sleep logged since \(Self.clockTime(wake, in: zone))")
    }

    func noSleepSinceShort(_ wake: Date, in zone: TimeZone) -> String {
        t("No sleep since \(Self.clockTime(wake, in: zone))")
    }

    /// "Since bedtime 12h 15m", "Tonight 7h 10m" while the night goes on, "Since 22:00 1h 15m" for a day
    /// without a logged night.
    func dayTotal(_ snapshot: SleepWidgetSnapshot) -> String {
        let length = duration(TimeInterval(snapshot.daySleepMinutes) * 60)
        if snapshot.day.isTonight { return t("Tonight \(length)") }
        guard !snapshot.day.hasBedtime else { return t("Since bedtime \(length)") }
        return t("Since \(Self.clockTime(snapshot.day.start, in: snapshot.timeZone)) \(length)")
    }

    func actionTitle(isAsleep: Bool) -> String {
        isAsleep ? stopSleep : startSleep
    }

    func inlineText(_ snapshot: SleepWidgetSnapshot) -> String {
        if let since = snapshot.noSleepSince {
            return noSleepSinceShort(since, in: snapshot.timeZone)
        }
        let status = statusHeadline(snapshot, compact: true)
        guard let target = snapshot.target, let window = snapshot.window, let phase = snapshot.phase else {
            return status
        }
        switch phase {
        case .windowOpen:
            return t("Window open")
        case .pastWindow:
            return t("Past typical window")
        case .beforeWindow:
            if snapshot.isAsleep {
                return "\(status) · ~\(Self.clockTime(window.pointEstimate, in: snapshot.timeZone))"
            }
            return
                "\(status) · \(compactTargetTitle(target)) \(Self.clockTime(window.windowStart, in: snapshot.timeZone))"
        }
    }

    func statusIcon(_ status: SleepWidgetStatus) -> String {
        switch status {
        case .asleep: "moon.zzz.fill"
        case .awake: "sun.max.fill"
        case .notYet: "moon.zzz"
        }
    }
}
