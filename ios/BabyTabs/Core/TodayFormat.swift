import BabyTabsCore
import Foundation

/// A tile's preformatted status: the bold value and the muted line under it.
nonisolated struct TileStatus: Equatable, Sendable {
    var value: String
    var meta: String?
}

/// One row of Today's status block: what happened last over its details, and the day's total on the right.
nonisolated struct StatusRow: Equatable, Sendable {
    var kind: TrackedKind
    /// "Fed 45 min ago"; the kind's name with nothing logged, and on a past day, which shows only totals.
    var title: String
    /// "Bottle, 120 ml".
    var detail: String?
    /// The day's count over what it adds up to ("2 feeds" over "120 ml, 18 min"); nil with nothing counted.
    var total: TileStatus?
    /// The icon's kind: feed is a breastfeed or a bottle.
    var icon: EventKind
    /// A running sleep or breastfeed fills the row with its color.
    var running = false
    /// Today's vitamin D dose is late.
    var warning = false
}

/// One of the Sleep card's two columns: "Next nap" over "12:35–12:55" over "in about 35 min".
nonisolated struct SleepColumn: Equatable, Sendable {
    var label: String
    var value: String
    var detail: String
    /// The next nap or bedtime: its label is in the sleep color.
    var isNextSleep = false
}

/// A timeline row as it reads now, so the list redraws exactly when a text in it changes.
nonisolated struct TimelineRow: Equatable, Sendable, Identifiable {
    var id: String
    var time: String
    var kind: EventKind
    /// A night sleep, or a group with nothing but night sleep.
    var isNight = false
    /// What happened: "Nap, 1h 15m".
    var text: String
    var subline: String?
    var isRunning = false
    /// Who logged it; nil for a group.
    var initial: String?
    /// A sleep group's sleeps, newest first; empty for a single event.
    var parts: [TimelineRow] = []
}

/// What a pressed section of the Sleep card's track says: its length, and its clock range.
nonisolated struct SleepCallout: Equatable, Sendable {
    var title: String
    var range: String
}

/// One of the Sleep card's three columns: the value over its label.
nonisolated struct SleepStat: Equatable, Sendable {
    enum Kind: String, Sendable {
        case night = "Night"
        case naps = "Naps"
        case total = "Total"
        case wakings = "Wakings"
        case stretch = "Stretch"
    }

    var kind: Kind
    var label: String
    var value: String
}

/// What `SleepCard` draws on Settings › Night mode.
nonisolated struct SleepCardExample: Equatable, Sendable {
    var columns: [SleepColumn]
    var track: SleepTrack
    var stats: [SleepStat]
}

/// The iCloud sync row: a short `value` on the right when it works, else what is wrong under the name.
nonisolated struct SyncStatusText: Equatable, Sendable {
    var value: String?
    var detail: String?
    var isUpToDate = false
}

/// The current day and its sleep so far.
nonisolated struct DaySleep: Equatable, Sendable {
    var day: BabyDay
    var totals: DailyTotals
    /// When the running sleep started; nil while awake.
    var asleepSince: Date?
}

/// One line of the Sleep plan sheet.
nonisolated struct SleepPlanLine: Equatable, Sendable {
    var id: String
    var title: String
    var value = ""
    var detail: String?
}

/// How a Trends page starts: the answer, and a line under it.
nonisolated struct TrendsHeadline: Equatable, Sendable {
    var title: String
    var detail: String?
}

/// One figure under a Trends chart.
nonisolated struct TrendsTile: Equatable, Sendable {
    var label: String
    var value: String
    var detail: String
}

/// The Today formatters of `frontend/src/lib/format.ts`, in one UI language. Copy comes from the
/// String Catalog's `en`/`sv` tables, so tests can check both whatever the device language is.
nonisolated struct TodayFormat: Sendable {
    let language: String
    private let bundle: Bundle

    init(language: String) {
        self.language = language
        // The language's own table, so a String Catalog lookup follows the app's choice rather
        // than the device's preferred languages.
        bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    func t(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }

    // MARK: Durations

    /// "1h 24m" / "55 min" / "3h"; rounded to the minute, never negative.
    func duration(_ interval: TimeInterval) -> String {
        let total = max(0, Int((interval / 60).rounded()))
        let hours = total / 60
        let minutes = total % 60
        if hours == 0 { return t("\(minutes) min") }
        if minutes == 0 { return t("\(hours)h") }
        let padded = String(format: "%02d", minutes)
        return t("\(hours)h \(padded)m")
    }

    func elapsedSince(_ start: Date, now: Date) -> String {
        duration(now.timeIntervalSince(start))
    }

    func relativeTime(_ at: Date, now: Date) -> String {
        t("\(elapsedSince(at, now: now)) ago")
    }

    /// Gregorian in the app's zone (Stockholm, or the device's with "Same as iPhone"), read
    /// fresh so a switch applies without relaunch.
    private static var appCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        return calendar
    }

    /// A 24-hour Stockholm clock time, "00:05" at midnight; the same in both languages.
    static func clockTime(_ at: Date) -> String {
        let time = appCalendar.dateComponents([.hour, .minute], from: at)
        return String(format: "%02d:%02d", time.hour!, time.minute!)
    }

    // MARK: Feeds and diapers

    func diaperType(_ type: DiaperType, size: DiaperSize?) -> String {
        // Whole phrases rather than "\(type), \(size)": Swedish may need to inflect the size.
        switch (type, size ?? .small) {
        case (.empty, _): t("Dry")
        case (.pee, .small): t("Pee, small")
        case (.pee, .large): t("Pee, large")
        case (.poop, .small): t("Poop, small")
        case (.poop, .large): t("Poop, large")
        case (.both, .small): t("Both, small")
        case (.both, .large): t("Both, large")
        }
    }

    /// The side with more minutes first; a tie goes to the left.
    func sortedBreastSides(left: Int, right: Int) -> (String, Int, String, Int) {
        left >= right ? (t("L"), left, t("R"), right) : (t("R"), right, t("L"), left)
    }

    /// "Bottle, 120 ml", "Breast, right 12 min" or "Breast, left 10 min, right 8 min".
    func feedDescription(_ detail: EventDetail) -> String {
        switch detail {
        case .breastfeed(let minutes, let left, let right):
            named(t("Breast"), breastSides(left: left, right: right) ?? duration(Double(minutes) * 60))
        case .bottle(let amountMl): named(t("Bottle"), t("\(amountMl) ml"))
        case .sleep, .diaper, .vitaminD: ""
        }
    }

    /// The sides that were fed on, "left 10 min, right 8 min"; nil before either has a minute.
    private func breastSides(left: Int, right: Int) -> String? {
        let sides = [(BreastSide.left, left), (.right, right)].filter { $0.1 > 0 }
            .map { "\(sideLabel($0.0).lowercased()) \(duration(Double($0.1) * 60))" }
        return sides.isEmpty ? nil : sides.joined(separator: ", ")
    }

    private func named(_ name: String, _ detail: String) -> String { "\(name), \(detail)" }

    /// `diaperType` as Today says it, where "Both" would leave open both of what.
    func diaperDescription(_ type: DiaperType, size: DiaperSize?) -> String {
        guard type == .both else { return diaperType(type, size: size) }
        return size == .large ? t("Pee and poop, large") : t("Pee and poop, small")
    }

    func sideLabel(_ side: BreastSide) -> String {
        side == .left ? t("Left") : t("Right")
    }

    /// Time on the current side, or "Paused" when no side runs.
    func activeFeedStatus(_ active: ActiveBreastfeed, now: Date) -> String {
        guard !active.isPaused, let start = active.currentSideStartedAt else { return t("Paused") }
        return elapsedSince(start, now: now)
    }

    // MARK: Running breastfeed

    /// The current side's "05:32" (PWA `formatTimer`): minutes keep counting past an hour.
    func timer(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded()))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    /// Under "Breastfeeding": "12 min in total, started 12:00".
    func breastfeedTotal(minutes: Int, startedAt: Date?) -> String {
        let length = duration(Double(minutes) * 60)
        guard let startedAt else { return t("\(length) in total") }
        return t("\(length) in total, started \(Self.clockTime(startedAt))")
    }

    /// "Switch to Right"; `side` is the one switched to.
    func switchTo(_ side: BreastSide) -> String {
        let label = sideLabel(side)
        return t("Switch to \(language == "sv" ? label.lowercased() : label)")
    }

    /// A side tile's caption in the running drawer. `running`: a segment is open; `current`: the tile
    /// is its side, or the side that was paused.
    func sideTileCaption(running: Bool, current: Bool) -> String {
        switch (running, current) {
        case (true, true): t("Feeding now")
        case (true, false): t("Tap to switch")
        case (false, true): t("Paused")
        case (false, false): t("Tap to resume")
        }
    }

    /// VoiceOver's label for a side tile: "Left, 5 min, Feeding now", "Right, 0 min, Switch to Right".
    func sideTileLabel(_ side: BreastSide, minutes: Int, paused: Bool, current: Bool) -> String {
        let spoken = paused || current ? sideTileCaption(running: !paused, current: current) : switchTo(side)
        return "\(sideLabel(side)), \(duration(Double(minutes) * 60)), \(spoken)"
    }

    func startSide(_ side: BreastSide) -> String { side == .left ? t("Start left") : t("Start right") }

    /// Why a side is suggested. The reasons that name a side name the other one.
    func suggestionReason(_ suggestion: BreastSuggestion) -> String {
        switch (suggestion.reason, suggestion.side) {
        case (.otherSideOnly, .right): t("Last was left")
        case (.otherSideOnly, .left): t("Last was right")
        case (.shorter, _): t("Shorter last time")
        case (.otherSideStarted, .right): t("Last started left")
        case (.otherSideStarted, .left): t("Last started right")
        }
    }

    /// The confirmation's line: "18 min · L10/R8".
    func savedBreastfeed(durationMinutes: Int, leftMinutes: Int, rightMinutes: Int) -> String {
        let (first, firstMinutes, second, secondMinutes) = sortedBreastSides(left: leftMinutes, right: rightMinutes)
        return t("\(duration(Double(durationMinutes) * 60)) · \(first)\(firstMinutes)/\(second)\(secondMinutes)")
    }

    // MARK: Edit breastfeeding

    /// The first rule the sides break, naming the 1-based row.
    func segmentError(_ error: SegmentValidationError) -> String {
        let position = (error.index ?? 0) + 1
        return switch error.rule {
        case .empty: t("A session needs at least one side. Delete the event instead.")
        case .overMax: t("A session can have at most \(BreastfeedSegments.maxSegments) sides.")
        case .incomplete: t("Side \(position) needs both a start and an end.")
        case .endsBeforeStart: t("Side \(position) ends before it starts.")
        case .overlapping: t("Side \(position) starts before the previous one ends.")
        }
    }

    /// "Today, 14:05–14:35"; nil while no side is complete.
    func feedWindow(_ summary: SegmentSummary, now: Date) -> String? {
        guard let start = summary.startedAt, let end = summary.endedAt else { return nil }
        return dayText(start, now: now, range(start, end))
    }

    /// The fed length, pauses excluded; a dash while no side is complete.
    func breastfeedLength(_ summary: SegmentSummary) -> String {
        summary.startedAt == nil ? t("—") : duration(Double(summary.totalMinutes) * 60)
    }

    /// "L10/R15", left first like the running drawer's tiles.
    func sideTotals(_ summary: SegmentSummary) -> String {
        "\(t("L"))\(summary.leftMinutes)/\(t("R"))\(summary.rightMinutes)"
    }

    /// A side's "12:29–12:39" and "10 min"; a dash and no length until both times are set.
    func sideTimes(_ side: EditableSegment) -> TileStatus {
        guard let start = side.startedAt else { return TileStatus(value: t("—")) }
        guard let end = side.endedAt else { return TileStatus(value: range(start, nil)) }
        return TileStatus(value: range(start, end), meta: end < start ? nil : elapsedSince(start, now: end))
    }

    // MARK: Summary card

    func sleepTotal(minutes: Int) -> String {
        minutes <= 0 ? t("—") : duration(Double(minutes) * 60)
    }

    /// "120 ml, 18 min": bottle millilitres and breast minutes share a line but are never added. nil
    /// before either has any.
    func feedTotal(_ totals: DailyTotals) -> String? {
        let bottle = totals.bottleMl > 0 ? t("\(totals.bottleMl) ml") : nil
        let breast = totals.breastfeedMinutes > 0 ? duration(Double(totals.breastfeedMinutes) * 60) : nil
        let parts = [bottle, breast].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "3 pee, 1 poop", and ", 1 dry" when there are dry ones.
    func diaperBreakdown(_ counts: DiaperCounts) -> String {
        let wet = t("\(counts.pee) pee, \(counts.poop) poop")
        guard counts.empty > 0 else { return wet }
        return "\(wet), \(counts.empty == 1 ? t("1 dry") : t("\(counts.empty) dry"))"
    }

    func changes(_ count: Int) -> String {
        count == 1 ? t("1 change") : t("\(count) changes")
    }

    func naps(_ count: Int) -> String {
        count == 1 ? t("1 nap") : t("\(count) naps")
    }

    /// The Sleep row's meta line: night sleep reads as night, never as a nap (`NightSleepRule`).
    func sleepMeta(_ totals: DailyTotals) -> String {
        guard totals.sleepCount > totals.napCount else { return naps(totals.napCount) }
        guard totals.napCount > 0 else { return t("night") }
        // No-break spaces keep "1 h 15 min" whole when the line wraps (Swedish, large text).
        let night = duration(Double(totals.nightMinutes) * 60).replacingOccurrences(of: " ", with: "\u{00A0}")
        let napTime = duration(Double(totals.napMinutes) * 60).replacingOccurrences(of: " ", with: "\u{00A0}")
        return t("\(night) night · \(naps(totals.napCount)) \(napTime)")
    }

    func feeds(_ count: Int) -> String {
        count == 1 ? t("1 feed") : t("\(count) feeds")
    }

    // MARK: Baby age

    /// The baby's age on today's Stockholm date; a future birth date reads as newborn.
    func babyAge(birthDate: String, now: Date) -> String {
        babyAge(birthDate: birthDate, on: AppTimeZone.appDateString(at: now)) ?? t("Newborn")
    }

    /// `formatBabyAgeOn`: Newborn, then days to two weeks, weeks to three months, months (and
    /// weeks) to two years, then years and months. `nil` before the birth date.
    func babyAge(birthDate: String, on date: String) -> String? {
        guard let birth = Self.utcDate(birthDate), let day = Self.utcDate(date) else { return nil }
        let utc = Self.utc
        let totalDays = utc.dateComponents([.day], from: birth, to: day).day!
        if totalDays < 0 { return nil }
        if totalDays == 0 { return t("Newborn") }
        if totalDays < 14 { return t("\(totalDays)d") }

        // The remainder counts from the monthly anniversary.
        let b = utc.dateComponents([.year, .month, .day], from: birth)
        let months = Self.fullMonths(from: birth, to: day)
        if months < 3 {
            let weeks = totalDays / 7
            let days = totalDays % 7
            return days == 0 ? t("\(weeks)w") : t("\(weeks)w \(days)d")
        }
        if months < 24 {
            // Like JS `Date.UTC`, a day the target month lacks rolls forward (Aug 31 + 6 months →
            // Mar 3), which can land after `day`; the clamp reads that as the plain month.
            let rolled = utc.date(from: DateComponents(year: b.year!, month: b.month! + months, day: 1))!
                .addingTimeInterval(Double(b.day! - 1) * 86_400)
            let weeks = max(0, Int(floor(day.timeIntervalSince(rolled) / (7 * 86_400))))
            return weeks == 0 ? t("\(months)mo") : t("\(months)mo \(weeks)w")
        }
        let years = months / 12
        let rest = months % 12
        return rest == 0 ? t("\(years)y") : t("\(years)y \(rest)mo")
    }

    /// The age in Trends' weight list, rounded down: "5 days old" to two weeks, "9 weeks old" to three
    /// months, "5 months old" to two years; the rest as `babyAge`.
    func babyAgeOld(birthDate: String, on date: String) -> String? {
        guard let birth = Self.utcDate(birthDate), let day = Self.utcDate(date), birth < day else {
            return babyAge(birthDate: birthDate, on: date)
        }
        let days = Self.utc.dateComponents([.day], from: birth, to: day).day!
        let months = Self.fullMonths(from: birth, to: day)
        if days == 1 { return t("1 day old") }
        if days < 14 { return t("\(days) days old") }
        if months < 3 { return t("\(days / 7) weeks old") }
        if months < 24 { return t("\(months) months old") }
        return babyAge(birthDate: birthDate, on: date)
    }

    /// Whole calendar months between two UTC dates.
    private static func fullMonths(from birth: Date, to day: Date) -> Int {
        let b = utc.dateComponents([.year, .month, .day], from: birth)
        let n = utc.dateComponents([.year, .month, .day], from: day)
        return (n.year! - b.year!) * 12 + (n.month! - b.month!) - (n.day! < b.day! ? 1 : 0)
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func utcDate(_ date: String) -> Date? {
        AppTimeZone.utcMidnight(date)
    }

    // MARK: Timeline

    /// The day's rows, newest first, close sleeps grouped. Running rows count up to `now`. `predicted` is
    /// the prediction's state, so night or nap is what the Sleep card counts. `today` is the calendar's.
    func timelineRows(
        _ model: TodayViewModel, now: Date, today: String, predicted: SleepPredictionState?, nightWindow: NightWindow
    ) -> [TimelineRow] {
        let events = model.events.map { event in
            var event = event
            event.detail = liveDetail(event, active: model.activeBreastfeed, now: now)
            return event
        }
        func isNight(_ event: TimelineEvent) -> Bool {
            event.detail.kind == .sleep
                && TodayRules.isNight(event, now: now, predicted: predicted, nightWindow: nightWindow)
        }
        func row(_ event: TimelineEvent) -> TimelineRow {
            let night = isNight(event)
            let hasLength = event.detail.kind == .sleep || event.detail.kind == .breastfeed
            let running = hasLength && event.endedAt == nil
            let text = timelineText(event.detail, isNight: night)
            let sublines = [
                bothSides(event.detail),
                timelineSubline(at: event.at, endedAt: hasLength ? event.endedAt : nil, day: model.day, today: today),
            ].compactMap { $0 }
            return TimelineRow(
                id: event.id, time: Self.clockTime(event.at), kind: event.detail.kind, isNight: night,
                text: running ? t("\(text) so far") : text,
                subline: sublines.isEmpty ? nil : sublines.joined(separator: " · "),
                isRunning: running, initial: event.loggedByInitial)
        }
        return TodayRules.groupTimelineEvents(events).map { item in
            switch item {
            case .event(let event): return row(event)
            case .sleepGroup(let group):
                let nights = group.events.filter(isNight).count
                let name =
                    nights == group.events.count ? t("Night sleep") : nights == 0 ? t("Nap") : t("Sleep")
                let length = duration(Double(group.totalMinutes) * 60)
                return TimelineRow(
                    id: group.id, time: Self.clockTime(group.at), kind: .sleep, isNight: nights == group.events.count,
                    text: named(name, t("\(length) in \(group.events.count) parts")),
                    subline: timelineSubline(at: group.at, endedAt: group.endedAt, day: model.day, today: today),
                    parts: group.events.map(row))
            }
        }
    }

    /// What happened: "Night sleep, 11h", "Breast, right 12 min", "Diaper, pee and poop, large".
    private func timelineText(_ detail: EventDetail, isNight: Bool) -> String {
        switch detail {
        case .sleep(let minutes): named(isNight ? t("Night sleep") : t("Nap"), duration(Double(minutes) * 60))
        case .breastfeed(let minutes, let left, let right) where left > 0 && right > 0:
            // The sides are on the second line.
            named(t("Breast"), duration(Double(minutes) * 60))
        case .bottle, .breastfeed: feedDescription(detail)
        case .diaper(let type, let size): named(t("Diaper"), diaperDescription(type, size: size).lowercased())
        case .vitaminD(let drops): named(t("Vitamin D"), t("\(drops) drops"))
        }
    }

    private func bothSides(_ detail: EventDetail) -> String? {
        guard case .breastfeed(_, let left, let right) = detail, left > 0, right > 0 else { return nil }
        return breastSides(left: left, right: right)
    }

    /// A running sleep or breastfeed as of `now`; the rest as read.
    private func liveDetail(_ event: TimelineEvent, active: ActiveBreastfeed?, now: Date) -> EventDetail {
        func minutes(since start: Date) -> Int { max(0, Int((now.timeIntervalSince(start) / 60).rounded())) }
        guard event.endedAt == nil else { return event.detail }
        if case .sleep = event.detail { return .sleep(durationMinutes: minutes(since: event.at)) }
        guard case .breastfeed = event.detail, let active, active.eventId == event.id else { return event.detail }
        let open = active.currentSideStartedAt.map(minutes(since:)) ?? 0
        let left = active.leftMinutes + (active.currentSide == .left ? open : 0)
        let right = active.rightMinutes + (active.currentSide == .right ? open : 0)
        return .breastfeed(durationMinutes: left + right, leftMinutes: left, rightMinutes: right)
    }

    /// The line in an empty timeline's place.
    func emptyTimeline(isToday: Bool, everLogged: Bool) -> String {
        guard isToday else { return t("Nothing logged this day") }
        return everLogged ? t("Nothing logged yet today") : t("What you log shows up here, newest first.")
    }

    /// "14:00–15:30" for a finished sleep/breastfeed, "14:00 –" while it runs, a bare "14:00" for
    /// the instant kinds (whose end equals their start), chosen by kind.
    func eventTime(_ event: TimelineEvent) -> String {
        switch event.detail.kind {
        case .bottle, .diaper, .vitaminD: Self.clockTime(event.at)
        case .sleep, .breastfeed: range(event.at, event.endedAt)
        }
    }

    func sleepGroupTime(at: Date, endedAt: Date?) -> String {
        range(at, endedAt)
    }

    private func range(_ start: Date, _ end: Date?) -> String {
        let startText = Self.clockTime(start)
        guard let end else { return t("\(startText) –") }
        return t("\(startText)–\(Self.clockTime(end))")
    }

    /// A finished session's end on its timeline row's second line.
    func until(_ end: Date) -> String { t("until \(Self.clockTime(end))") }

    /// A row's second line on `day`'s timeline: "until 15:30", with "prev. day" when it started on the
    /// calendar date before the day's, and "into next day" (or "into today") when it ended on the one
    /// after. A day whose night goes on has its evening's rows together and needs no markers. `today`
    /// is the calendar's.
    func timelineSubline(at: Date, endedAt: Date?, day: BabyDay, today: String) -> String? {
        let marksDates = !day.isTonight && day.date <= today
        var parts: [String] = []
        if marksDates, TodayRules.startedBefore(at, date: day.date) { parts.append(t("prev. day")) }
        if let endedAt { parts.append(until(endedAt)) }
        if marksDates, TodayRules.endedAfter(at: at, endedAt: endedAt, date: day.date) {
            let next = try? AppTimeZone.nextDateString(day.date)
            parts.append(next == today ? t("into today") : t("into next day"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The date switcher's label: "Tonight", "Today, Dec 4", "Yesterday, Dec 3", "Tue, Dec 1".
    /// `today` is the calendar's: during the evening the current day has tomorrow's date, and the day
    /// before it is still today.
    func dayLabel(_ date: String, current: BabyDay, today: String) -> String {
        guard let day = Self.utcDate(date) else { return date }
        if date == current.date, current.isTonight { return t("Tonight") }
        let monthDay = day.formatted(monthDayStyle)
        let today = min(current.date, today)
        if date == today || date == current.date { return t("Today, \(monthDay)") }
        if let yesterday = try? AppTimeZone.previousDateString(today), date == yesterday {
            return t("Yesterday, \(monthDay)")
        }
        return weekdayLabel(date)
    }

    /// A time with its day: "Today, …", "Yesterday, …" or "Tue, Dec 1, …".
    private func dayText(_ at: Date, now: Date, _ text: String) -> String {
        let (today, yesterday) = AppTimeZone.timelineDates(now: now)
        let day = AppTimeZone.appDateString(at: at)
        if day == today { return t("Today, \(text)") }
        if day == yesterday { return t("Yesterday, \(text)") }
        return "\(weekdayLabel(day)), \(text)"
    }

    /// "Tue, Dec 1".
    private func weekdayLabel(_ date: String) -> String {
        Self.utcDate(date)?.formatted(monthDayStyle.weekday(.abbreviated)) ?? date
    }

    private var monthDayStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: Self.utc, timeZone: Self.utc.timeZone).month(.abbreviated).day()
    }

    // MARK: Settings

    /// A member's "Joined Jul 29, 2026", on the Stockholm calendar like every other day in the app.
    func joined(_ at: Date) -> String {
        let date = at.formatted(
            Date.FormatStyle(locale: locale, calendar: Self.appCalendar, timeZone: Self.appCalendar.timeZone).month(
                .abbreviated
            ).day().year())
        return t("Joined \(date)")
    }

    private var locale: Locale { Locale(identifier: language == "sv" ? "sv-SE" : "en-US") }

    // MARK: Heroes

    func sleepingTitle(_ babyName: String) -> String { t("\(babyName) is sleeping") }

    /// Under "Freja is asleep": "40 min, usually wakes around 13:55", the Sleep card's time; only the length
    /// without a prediction.
    func sleepingSubtitle(_ start: Date, prediction: SleepPrediction?, now: Date) -> String {
        let length = elapsedSince(start, now: now)
        let track = SleepTrack.forCard(prediction, runningSince: start, awakeSince: nil, now: now)
        guard let track, track.target == .wake else { return length }
        return t("\(length), usually wakes around \(Self.clockTime(track.point))")
    }

    // MARK: Live Activity

    /// A running sleep's Live Activity copy (SWF-73), in the app's language rather than the device's.
    func liveActivityState(_ sleep: SleepLiveActivityDesired) -> SleepActivityAttributes.ContentState {
        let kindLabel: String
        let subtitleKind: String
        switch sleep.kind {
        case .night:
            kindLabel = t("Night")
            subtitleKind = t("Night sleep")
        case .nap(let ordinal):
            kindLabel = t("Nap")
            subtitleKind = t("Nap \(ordinal)")
        }
        let wake = sleep.expectedWake
        return SleepActivityAttributes.ContentState(
            babyName: sleep.babyName, startedAt: sleep.startedAt, expectedWakeStart: wake?.windowStart,
            expectedWakePoint: wake?.pointEstimate, expectedWakeEnd: wake?.windowEnd,
            multipleBabies: sleep.multipleBabies, headerTitle: sleepingTitle(sleep.babyName),
            subtitle: "\(subtitleKind) · \(t("since \(Self.clockTime(sleep.startedAt))"))",
            expandedLeadingLabel: "\(sleep.babyName) · \(kindLabel)", startClockLabel: Self.clockTime(sleep.startedAt),
            wakeWindowLabel: wake.map { "\(t("Wake")) \(timeWindow($0.windowStart, $0.windowEnd))" },
            watchTitle: sleep.multipleBabies ? sleep.babyName : t("Asleep"),
            watchWakeLabel: wake.map { t("wake ~\(Self.clockTime($0.pointEstimate))") },
            stopButtonTitle: t("Stop sleep"))
    }

    func feedingTitle(_ babyName: String) -> String { t("\(babyName) is feeding") }

    /// "Left · 12 min", or "Left · Paused".
    func feedingSubtitle(_ active: ActiveBreastfeed, now: Date) -> String {
        t("\(sideLabel(active.currentSide)) · \(activeFeedStatus(active, now: now))")
    }

    // MARK: Status texts

    /// "Fed 45 min ago" over "Bottle, 120 ml"; a running breastfeed wins over the last finished feed.
    func feedStatus(active: ActiveBreastfeed?, lastFeed: LastFeed?, now: Date) -> TileStatus {
        if let active {
            guard !active.isPaused, let start = active.currentSideStartedAt else {
                return TileStatus(value: t("Feeding paused"), meta: sideLabel(active.currentSide))
            }
            return TileStatus(
                value: t("Feeding now"), meta: named(sideLabel(active.currentSide), elapsedSince(start, now: now)))
        }
        guard let lastFeed else { return TileStatus(value: t("Feed"), meta: t("Nothing logged yet")) }
        return TileStatus(
            value: isJustNow(lastFeed.at, now: now)
                ? t("Fed just now") : t("Fed \(elapsedSince(lastFeed.at, now: now)) ago"),
            meta: feedDescription(lastFeed.detail))
    }

    func diaperStatus(_ last: DiaperSummary?, now: Date) -> TileStatus {
        guard let last else { return TileStatus(value: t("Diaper"), meta: t("Nothing logged yet")) }
        return TileStatus(
            value: isJustNow(last.at, now: now)
                ? t("Changed just now") : t("Changed \(elapsedSince(last.at, now: now)) ago"),
            meta: diaperDescription(last.diaperType, size: last.size))
    }

    /// Where the length would read "0 min".
    private func isJustNow(_ at: Date, now: Date) -> Bool { now.timeIntervalSince(at) < 30 }

    /// "Given 12:10 by Ada". `givenLastNight` is yesterday's dose, while a night goes on past midnight.
    func vitaminDStatus(
        _ dose: VitaminDSummary?, pending: Bool = false, missedYesterday: Bool = false, givenLastNight: Date? = nil
    ) -> String {
        if pending { return t("Logging…") }
        if let dose {
            let at = Self.clockTime(dose.at)
            guard let name = dose.loggedByName, !name.isEmpty else { return t("Given \(at)") }
            return t("Given \(at) by \(name)")
        }
        if let givenLastNight { return t("Given yesterday \(Self.clockTime(givenLastNight))") }
        return missedYesterday ? t("Not given yet today, missed yesterday") : t("Not given yet today")
    }

    // MARK: Status list

    /// Today's status block (SWF-57): one row per kind, what happened last and the day's total. A
    /// past day keeps only the kinds with a total, by name.
    func statusRows(
        _ model: TodayViewModel, preferences: HouseholdPreferences?, isToday: Bool, now: Date,
        nightWindow: NightWindow, vitaminDLate: Bool = false, missedVitaminDYesterday: Bool = false,
        vitaminDYesterday: Date? = nil, vitaminDPending: Bool = false
    ) -> [StatusRow] {
        // Past-day totals never tick: they are computed as of the fetch.
        let totals = TodayRules.buildDailyTotals(
            model.events, now: isToday ? now : model.fetchedAt, nightWindow: nightWindow)
        let totalKinds = TodayRules.summaryRowKinds(totals, diaperCounts: model.diaperCounts, preferences: preferences)
        let running =
            isToday
            ? RunningSessions(sleep: model.runningSleepStartedAt != nil, feed: model.activeBreastfeed != nil)
            : RunningSessions(sleep: false, feed: false)
        let isTonight = isToday && model.day.isTonight
        // The count, over what it adds up to or, during the night, what it counts from.
        func total(_ count: String, _ sum: String?) -> TileStatus {
            TileStatus(value: count, meta: isTonight ? t("since bedtime") : sum)
        }
        return TodayRules.statusRowKinds(preferences, running: running, totalKinds: totalKinds, isToday: isToday).map {
            kind in
            switch kind {
            case .sleep:
                // A past day's totals only: today's sleep is on the Sleep card (SWF-78).
                return StatusRow(
                    kind: kind, title: t("Sleep"),
                    total: TileStatus(value: sleepTotal(minutes: totals.sleepMinutes), meta: sleepMeta(totals)),
                    icon: .sleep)
            case .feed:
                // A past day's feeds are the whole day's, in the breastfeed color as the summary had.
                let breast = !isToday || model.activeBreastfeed != nil || model.lastFeed?.detail.kind == .breastfeed
                let status =
                    isToday ? feedStatus(active: model.activeBreastfeed, lastFeed: model.lastFeed, now: now) : nil
                return StatusRow(
                    kind: kind, title: status?.value ?? t("Feed"), detail: status?.meta,
                    total: totalKinds.contains(.feed) ? total(feeds(totals.feedCount), feedTotal(totals)) : nil,
                    icon: breast ? .breastfeed : .bottle, running: running.feed)
            case .diaper:
                let status = isToday ? diaperStatus(model.lastDiaper, now: now) : nil
                return StatusRow(
                    kind: kind, title: status?.value ?? t("Diaper"), detail: status?.meta,
                    total: totalKinds.contains(.diapers)
                        ? total(changes(model.diaperCounts.total), diaperBreakdown(model.diaperCounts)) : nil,
                    icon: .diaper)
            case .vitaminD:
                // Before midnight the evening's dose is still today's.
                let isPastMidnight = isTonight && AppTimeZone.appDateString(at: now) == model.day.date
                return StatusRow(
                    kind: kind, title: t("Vitamin D"),
                    detail: vitaminDStatus(
                        model.vitaminD, pending: vitaminDPending, missedYesterday: missedVitaminDYesterday,
                        givenLastNight: isPastMidnight ? vitaminDYesterday : nil),
                    icon: .vitaminD, warning: model.vitaminD == nil && vitaminDLate)
            }
        }
    }

    // MARK: Sleep card

    /// The Sleep card's columns: awake, the next sleep and then the time awake; asleep, the time asleep and
    /// then the usual wake time. Only the first of the two facts without a `track`, and none before the
    /// first sleep. Never says a time has been missed.
    func sleepColumns(runningSince: Date?, awakeSince: Date?, track: SleepTrack?, now: Date) -> [SleepColumn] {
        if let runningSince {
            let asleep = stretch(t("Asleep"), since: runningSince, now: now)
            guard let track else { return [asleep] }
            return [asleep, wakeColumn(t("Usually wakes"), track.point, now: now)]
        }
        guard let awakeSince else { return [] }
        let awake = stretch(t("Awake"), since: awakeSince, now: now)
        guard let track else { return [awake] }
        switch track.target {
        case .wake: return [wakeColumn(t("Morning wake"), track.point, now: now), awake]
        case .nap: return [nextSleep(t("Next nap"), track), awake]
        case .bedtime: return [nextSleep(t("Bedtime"), track), awake]
        }
    }

    private func stretch(_ label: String, since: Date, now: Date) -> SleepColumn {
        SleepColumn(
            label: label, value: elapsedSince(since, now: now), detail: t("since \(Self.clockTime(since))"))
    }

    private func nextSleep(_ label: String, _ track: SleepTrack) -> SleepColumn {
        let detail =
            switch track.phase {
            case .beforeWindow: inAbout(track.windowStart, now: track.now)
            case .windowOpen: t("a good time now")
            case .pastWindow: t("still a good time")
            }
        return SleepColumn(
            label: label, value: timeWindow(track.windowStart, track.windowEnd), detail: detail, isNextSleep: true)
    }

    private func wakeColumn(_ label: String, _ at: Date, now: Date) -> SleepColumn {
        SleepColumn(
            label: label, value: Self.clockTime(at), detail: now < at ? inAbout(at, now: now) : t("any time now"))
    }

    /// "in about 35 min": to 5 minutes, since the prediction knows no better, and never below 5.
    private func inAbout(_ at: Date, now: Date) -> String {
        let minutes = max(5, (at.timeIntervalSince(now) / 300).rounded() * 5)
        return t("in about \(duration(minutes * 60))")
    }

    /// The first day's hint; the second sentence only when naps are predicted.
    func firstSleepHint(_ babyName: String, predictsNaps: Bool) -> String {
        let start = t("Tap Sleep below when \(babyName) falls asleep.")
        return predictsNaps ? "\(start) \(t("The next nap time then shows up here."))" : start
    }

    /// The bubble over a pressed section: "Slept 45 min" over "21:02–21:47".
    func sleepTrackCallout(_ track: SleepTrack, _ section: SleepTrackSection) -> SleepCallout {
        switch section {
        case .done:
            let length = elapsedSince(track.start, now: track.now)
            return SleepCallout(
                title: track.asleep ? t("Slept \(length)") : t("Awake \(length)"),
                range: "\(Self.clockTime(track.start))–\(Self.clockTime(track.now))")
        case .wait:
            return SleepCallout(
                title: t("\(duration(track.windowStart.timeIntervalSince(track.now))) to the window"),
                range: "\(Self.clockTime(track.now))–\(Self.clockTime(track.windowStart))")
        case .window:
            let length = duration(track.windowEnd.timeIntervalSince(track.windowStart))
            let title =
                switch track.target {
                case .wake: t("Wake window · \(length)")
                case .nap: t("Nap window · \(length)")
                case .bedtime: t("Bedtime window · \(length)")
                }
            return SleepCallout(title: title, range: timeWindow(track.windowStart, track.windowEnd))
        }
    }

    /// VoiceOver's reading of the track: every active section's bubble, in order.
    func sleepTrackSummary(_ track: SleepTrack) -> String {
        track.activeSections.map { section in
            let callout = sleepTrackCallout(track, section)
            return "\(callout.title), \(callout.range)"
        }
        .joined(separator: ". ")
    }

    /// Last night · N naps · Since bedtime; while the night goes on, Tonight · N wakings · Longest
    /// stretch. A zero length reads "—".
    func sleepStats(_ totals: DailyTotals, day: BabyDay, awake: Bool) -> [SleepStat] {
        if day.isTonight {
            let wakings = totals.wakings(awake: awake)
            return [
                SleepStat(kind: .night, label: t("Tonight"), value: sleepTotal(minutes: totals.nightMinutes)),
                SleepStat(kind: .wakings, label: wakings == 1 ? t("Waking") : t("Wakings"), value: String(wakings)),
                SleepStat(
                    kind: .stretch, label: t("Longest stretch"),
                    value: sleepTotal(minutes: totals.longestStretchMinutes)),
            ]
        }
        return [
            SleepStat(kind: .night, label: t("Last night"), value: sleepTotal(minutes: totals.nightMinutes)),
            SleepStat(kind: .naps, label: naps(totals.napCount), value: sleepTotal(minutes: totals.napMinutes)),
            SleepStat(kind: .total, label: sinceLabel(day), value: sleepTotal(minutes: totals.sleepMinutes)),
        ]
    }

    /// "Since bedtime", or "Since 22:00" for a day without a logged night.
    func sinceLabel(_ day: BabyDay) -> String {
        day.hasBedtime ? t("Since bedtime") : t("Since \(Self.clockTime(day.start))")
    }

    /// The card's stats, as the summary rule has them: Sleep tracked and something slept this day.
    /// A running sleep ticks in them (`buildDailyTotals`) and counts as `predicted` has it.
    func sleepCardStats(
        _ model: TodayViewModel, preferences: HouseholdPreferences?, now: Date, nightWindow: NightWindow,
        predicted: SleepPredictionState? = nil
    ) -> [SleepStat]? {
        let totals = TodayRules.buildDailyTotals(
            model.events, now: now, predicted: predicted, nightWindow: nightWindow)
        let kinds = TodayRules.summaryRowKinds(totals, diaperCounts: model.diaperCounts, preferences: preferences)
        guard kinds.contains(.sleep) else { return nil }
        return sleepStats(totals, day: model.day, awake: model.runningSleepStartedAt == nil)
    }

    // MARK: Charts

    /// "4 200": thousands grouped with a space in both languages.
    static func groupedGrams(_ grams: Int) -> String {
        var digits = String(abs(grams))
        var groups: [Substring] = []
        while digits.count > 3 {
            groups.insert(digits.suffix(3), at: 0)
            digits.removeLast(3)
        }
        groups.insert(Substring(digits), at: 0)
        return (grams < 0 ? "-" : "") + groups.joined(separator: " ")
    }

    /// "4 100 g".
    func grams(_ grams: Int) -> String { t("\(Self.groupedGrams(grams)) g") }

    /// "+300 g", "−80 g" (typographic minus), "±0 g".
    func weightDelta(_ grams: Int) -> String {
        (grams > 0 ? "+" : grams < 0 ? "−" : "±") + self.grams(abs(grams))
    }

    /// "5.2 kg", "4.65 kg": up to two decimals.
    func kilograms(_ grams: Int) -> String {
        t("\((Double(grams) / 1000).formatted(.number.precision(.fractionLength(0...2)).locale(locale))) kg")
    }

    /// "5.2 kg on Dec 2", then "Up 550 g in 3 weeks, about 180 g a week"; nil without a weight.
    func weightHeadline(_ weights: [Weight], today: String) -> TrendsHeadline? {
        guard let latest = weights.last else { return nil }
        let date = ChartDate.short(latest.measuredOn, today: today, language: language)
        return TrendsHeadline(
            title: t("\(kilograms(latest.grams)) on \(date)"), detail: WeightChange(weights).map(weightChange))
    }

    private func weightChange(_ change: WeightChange) -> String {
        let length =
            change.weeks.map { t("\($0) weeks") } ?? (change.days == 1 ? t("1 day") : t("\(change.days) days"))
        if change.deltaGrams == 0 { return t("No change in \(length)") }
        let size = grams(abs(change.deltaGrams))
        let up = change.deltaGrams > 0
        guard let rate = change.gramsPerWeek.map(grams) else {
            return up ? t("Up \(size) in \(length)") : t("Down \(size) in \(length)")
        }
        return up
            ? t("Up \(size) in \(length), about \(rate) a week") : t("Down \(size) in \(length), about \(rate) a week")
    }

    /// The y-axis of the bar charts (PWA `formatHourAxisLabel`): "4h" on whole hours, else a duration.
    func hourTick(_ minutes: Double) -> String {
        minutes.truncatingRemainder(dividingBy: 60) == 0 ? t("\(Int(minutes) / 60)h") : duration(minutes * 60)
    }

    /// "Jul 1: 1h 05m", under a tapped bar.
    func barDetail(_ dateLabel: String, minutes: Int) -> String { t("\(dateLabel): \(duration(Double(minutes) * 60))") }

    // MARK: Sleep charts (SWF-70)

    /// "Dec 5 · 13h 20m · 9h 50m night · 3 naps 3h 30m", under a tapped pattern row.
    func patternDayDetail(_ day: SleepPatternStats.Day) -> String {
        let date = ChartDate.short(day.date, language: language)
        guard day.isLogged else { return t("\(date) · nothing logged") }
        return t("\(date) · \(duration(Double(day.totalMinutes) * 60)) · \(sleepMeta(Self.totals(day)))")
    }

    /// "Since bedtime: 6h 10m night · 2 naps 1h"; nil before the current day's first completed sleep.
    func sinceBedtime(_ stats: SleepPatternStats) -> String? {
        guard let current = stats.currentDay, let day = stats.days.last, day.isLogged else { return nil }
        return "\(sinceLabel(current)): \(sleepSplit(Self.totals(day)))"
    }

    private static func totals(_ day: SleepPatternStats.Day) -> DailyTotals {
        DailyTotals(
            sleepMinutes: day.totalMinutes, sleepCount: day.sleepCount, nightMinutes: day.nightMinutes,
            napMinutes: day.napMinutes, napCount: day.napCount)
    }

    func timeZoneChoice(followsDevice: Bool) -> String { followsDevice ? t("Same as iPhone") : "Stockholm" }

    /// Settings › Time zone: which zone times use (SWF-71 AC7, D6).
    func timeZoneFooter(followsDevice: Bool, device: TimeZone) -> String {
        followsDevice
            ? t("Times use this iPhone's time zone (\(AppTimeZone.displayName(device))).")
            : t("Times use Stockholm time.")
    }

    /// The Sleep plan's leap note (SWF-71 AC6, D5).
    func sleepPlanLeapNote(_ note: SleepPlanLeapNote) -> String {
        switch note {
        case .underWay(let leap):
            t("Leap \(leap) is under way. Naps are often shorter for a while; the plan follows what you log.")
        case .startsIn(let leap, 1):
            t("Leap \(leap) starts tomorrow. Naps are often shorter for a while; the plan follows what you log.")
        case .startsIn(let leap, let days):
            t(
                "Leap \(leap) starts in about \(days) days. Naps are often shorter for a while; the plan follows what you log."
            )
        }
    }

    /// The night and the naps with both lengths: "11h night · 1 nap 1h 15m", "11h night", "1 nap 1h 15m".
    private func sleepSplit(_ totals: DailyTotals) -> String {
        if totals.sleepCount > totals.napCount, totals.napCount > 0 { return sleepMeta(totals) }
        // No-break spaces as in `sleepMeta`.
        let length = duration(Double(totals.sleepMinutes) * 60).replacingOccurrences(of: " ", with: "\u{00A0}")
        return totals.napCount > 0 ? "\(naps(totals.napCount)) \(length)" : t("\(length) night")
    }

    /// "Nights are 20 min longer than the two weeks before", then "9h 42m on average". Nil while the only
    /// night is the current day's, which isn't averaged yet.
    func sleepHeadline(_ stats: SleepPatternStats) -> TrendsHeadline? {
        guard let nights = stats.summary?.nights else {
            return stats.hasNights
                ? nil : TrendsHeadline(title: t("No nights logged in these \(stats.days.count) days"))
        }
        let average = duration(minutes: nights.averageMinutes)
        guard let change = nights.change else { return TrendsHeadline(title: t("Nights are \(average) on average")) }
        let before = periodBefore(stats.days.count)
        let title =
            switch change {
            case .more(let minutes): t("Nights are \(duration(minutes: minutes)) longer than \(before)")
            case .less(let minutes): t("Nights are \(duration(minutes: minutes)) shorter than \(before)")
            case .same: t("Nights are about as long as \(before)")
            }
        return TrendsHeadline(title: title, detail: t("\(average) on average"))
    }

    /// "About 1h 55m a day", then "10 min less than the two weeks before"; nil before the first finished day.
    func breastfeedingHeadline(_ stats: BreastfeedingStats) -> TrendsHeadline? {
        guard let summary = stats.summary else { return nil }
        let before = periodBefore(stats.days.count)
        let detail: String? =
            switch summary.change {
            case .more(let minutes): t("\(duration(minutes: minutes)) more than \(before)")
            case .less(let minutes): t("\(duration(minutes: minutes)) less than \(before)")
            case .same: t("About the same as \(before)")
            case nil: nil
            }
        return TrendsHeadline(title: t("About \(duration(minutes: summary.aboutMinutes)) a day"), detail: detail)
    }

    private func periodBefore(_ days: Int) -> String {
        switch days {
        case 7: t("the week before")
        case 14: t("the two weeks before")
        default: t("the \(days) days before")
        }
    }

    func sleepTiles(_ summary: SleepPatternStats.Summary, typical: SleepPatternStats.TypicalRange) -> [TrendsTile] {
        let nights = summary.nights
        func value(_ minutes: Int?) -> String { minutes.map(duration(minutes:)) ?? "—" }
        return [
            TrendsTile(label: t("Night"), value: value(nights?.averageMinutes), detail: t("average")),
            TrendsTile(label: t("Naps"), value: value(summary.averageNapMinutes), detail: t("a day")),
            TrendsTile(label: t("Total"), value: value(summary.averageTotalMinutes), detail: typicalHours(typical)),
            TrendsTile(label: t("Longest"), value: value(nights?.longestStretchMinutes), detail: t("without waking")),
            TrendsTile(
                label: t("Wakings"), value: nights.map { wakingsPerNight($0.wakingsPerNight) } ?? "—",
                detail: t("a night")),
            TrendsTile(
                label: t("Bedtime"), value: nights.map { Self.clockMinute($0.medianBedtimeMinute) } ?? "—",
                detail: t("usually")),
            TrendsTile(
                label: t("Morning"), value: nights.map { Self.clockMinute($0.medianWakeMinute) } ?? "—",
                detail: t("usually")),
            TrendsTile(
                label: t("At night"), value: summary.nightSharePercent.map(percent) ?? "—", detail: t("of all sleep")),
        ]
    }

    func breastfeedingTiles(_ summary: BreastfeedingStats.Summary) -> [TrendsTile] {
        [
            TrendsTile(label: t("Feeds (Trends)"), value: String(summary.feedsPerDay), detail: t("a day")),
            TrendsTile(label: t("Length"), value: duration(minutes: summary.medianFeedMinutes), detail: t("usually")),
            TrendsTile(
                label: t("Sides"), value: "\(summary.leftPercent) / \(percent(100 - summary.leftPercent))",
                detail: t("left / right")),
        ]
    }

    private func duration(minutes: Int) -> String { duration(Double(minutes) * 60) }

    /// "76%", "76 %" in Swedish.
    private func percent(_ value: Int) -> String { value.formatted(.percent.locale(locale)) }

    func typicalHours(_ range: SleepPatternStats.TypicalRange) -> String { t("typical \(range.low)–\(range.high)h") }

    func typicalLegend(_ range: SleepPatternStats.TypicalRange) -> String { t("Typical \(range.low)–\(range.high)h") }

    func wakingsPerNight(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(locale))
    }

    /// "19:30" from minutes after midnight.
    static func clockMinute(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60 % 24, minute % 60) }

    func savedWeight(_ grams: Int) -> String { t("\(self.grams(grams)) · just now") }

    // MARK: Saved confirmations

    /// "1h 25m · 23:40–01:05": clock times only, even across midnight.
    func savedSleep(minutes: Int, startedAt: Date, endedAt: Date) -> String {
        t("\(duration(Double(minutes) * 60)) · \(range(startedAt, endedAt))")
    }

    /// The stop and past-sleep confirmation title, by `NightSleepRule` and the parent's call.
    func savedSleepTitle(startedAt: Date, endedAt: Date, kind: SleepKind? = nil, nightWindow: NightWindow) -> String {
        NightSleepRule.isNight(start: startedAt, end: endedAt, kind: kind, window: nightWindow)
            ? t("Night sleep logged") : t("Nap logged")
    }

    /// The top of Edit sleep and Log past sleep: "45 min" under "Nap" or "Night sleep"; a dash until
    /// the end is after the start.
    func sleepSummary(startedAt: Date, endedAt: Date, kind: SleepKind?, nightWindow: NightWindow) -> TileStatus {
        let isNight =
            NightSleepRule.effectiveKind(start: startedAt, end: endedAt, kind: kind, window: nightWindow) == .night
        return TileStatus(
            value: endedAt > startedAt ? elapsedSince(startedAt, now: endedAt) : t("—"),
            meta: isNight ? t("Night sleep") : t("Nap"))
    }

    /// The Time row of the bottle and diaper sheets: "Now, 12:00", or the `picked` time as "11:00",
    /// with its day when that isn't today.
    func logTime(_ picked: Date?, now: Date) -> String {
        picked.map { pickedTime($0, now: now) } ?? t("Now, \(Self.clockTime(now))")
    }

    private func pickedTime(_ at: Date, now: Date) -> String {
        let clock = Self.clockTime(at)
        let isToday = AppTimeZone.appDateString(at: at) == AppTimeZone.appDateString(at: now)
        return isToday ? clock : dayText(at, now: now, clock)
    }

    /// "120 ml · just now", or "120 ml · 11:00" with a picked time.
    func savedBottle(_ amountMl: Int, at: Date? = nil, now: Date) -> String {
        guard let at else { return t("\(amountMl) ml · just now") }
        return "\(t("\(amountMl) ml")) · \(pickedTime(at, now: now))"
    }

    func savedDiaper(_ option: DiaperOption, at: Date? = nil, now: Date) -> String {
        let name = diaperType(option.type, size: option.size)
        guard let at else { return t("\(name) · just now") }
        return "\(name) · \(pickedTime(at, now: now))"
    }

    // MARK: Nap prediction

    func timeWindow(_ start: Date, _ end: Date) -> String {
        let from = Self.clockTime(start)
        let to = Self.clockTime(end)
        return from == to ? from : "\(from)–\(to)"
    }

    /// The Sleep plan's three figures, the Sleep card's own.
    func sleepPlanStats(_ sleep: DaySleep) -> [SleepStat] {
        sleepStats(sleep.totals, day: sleep.day, awake: sleep.asleepSince == nil)
    }

    /// Over the plan's rows: "Tonight" while they are about the night going on, else "Rest of today".
    func sleepPlanHeading(_ prediction: SleepPrediction) -> String {
        prediction.expectedWake != nil && prediction.state != .asleep ? t("Tonight") : t("Rest of today")
    }

    /// The Sleep plan's lines, top to bottom: a no-sleep notice, the wake, the naps, "No more naps
    /// today" when nothing else is left, then bedtime. The naps are numbered on from the day's count.
    func sleepPlanLines(_ prediction: SleepPrediction, daySleep: DaySleep?) -> [SleepPlanLine] {
        var lines: [SleepPlanLine] = []
        if let since = prediction.noSleepSince {
            lines.append(SleepPlanLine(id: "sleepPlanNoSleepSince", title: noSleepSince(since)))
        }
        // Night sleep and a night waking both lead with the morning wake.
        if let wake = prediction.expectedWake {
            let asleep = prediction.state != .awake
            let since = asleep ? daySleep?.asleepSince ?? prediction.stretchStart : nil
            lines.append(
                SleepPlanLine(
                    id: "sleepPlanWake", title: asleep ? t("Wakes") : t("Morning wake"),
                    value: t("around \(Self.clockTime(wake.pointEstimate))"),
                    detail: since.map { t("Asleep since \(Self.clockTime($0))") }))
        }
        let naps = [prediction.nextNap].compactMap { $0 } + prediction.remainingNaps
        let first = nextNapNumber(daySleep)
        for (index, nap) in naps.enumerated() {
            lines.append(napLine(nap, number: first + index, id: "sleepPlanNap-\(index)"))
        }
        if naps.isEmpty && prediction.state == .awake && prediction.expectedWake == nil
            && prediction.noSleepSince == nil
        {
            lines.append(SleepPlanLine(id: "sleepPlanNoNaps", title: t("No more naps today")))
        }
        if let bed = prediction.projectedBedtime {
            lines.append(
                SleepPlanLine(
                    id: "sleepPlanBedtime", title: t("Bedtime"), value: timeWindow(bed.windowStart, bed.windowEnd)))
        }
        return lines
    }

    /// The number the next nap gets: one past the day's naps, a running one included.
    private func nextNapNumber(_ daySleep: DaySleep?) -> Int { (daySleep?.totals.napCount ?? 0) + 1 }

    private func napLine(_ nap: PredictedNap, number: Int, id: String) -> SleepPlanLine {
        SleepPlanLine(
            id: id, title: t("Nap \(number)"), value: timeWindow(nap.windowStart, nap.windowEnd),
            detail: t("About \(duration(Double(nap.usualMinutes) * 60))"))
    }

    // MARK: Sleep plan day and controls (SWF-72)

    /// The day strip as one VoiceOver sentence: "Slept 7h 10m since bedtime. Nap 2 14:45. Bedtime 19:30."
    func sleepPlanDayLabel(_ prediction: SleepPrediction, daySleep: DaySleep?) -> String {
        var parts: [String] = []
        if let daySleep, daySleep.totals.sleepMinutes > 0 {
            let length = duration(Double(daySleep.totals.sleepMinutes) * 60)
            parts.append(
                daySleep.day.hasBedtime
                    ? t("Slept \(length) since bedtime.")
                    : t("Slept \(length) since \(Self.clockTime(daySleep.day.start))."))
        }
        if let wake = prediction.expectedWake {
            parts.append(t("Expected wake \(Self.clockTime(wake.pointEstimate))."))
        } else if let nap = prediction.nextNap ?? prediction.remainingNaps.first {
            parts.append("\(t("Nap \(nextNapNumber(daySleep))")) \(Self.clockTime(nap.pointEstimate)).")
        }
        if let bed = prediction.projectedBedtime {
            parts.append(t("Bedtime \(Self.clockTime(bed.pointEstimate))."))
        }
        return parts.joined(separator: " ")
    }

    /// The nap picker's first choice: "Auto (3)", or "Auto" when there is no count (at night).
    func autoNapCount(_ count: Int?) -> String {
        count.map { t("Auto (\($0))") } ?? t("Auto")
    }

    /// A What-if choice: "now" or "in 15 min".
    func whatIfOffset(_ minutes: Int) -> String {
        minutes == 0 ? t("now") : t("in \(minutes) min")
    }

    /// What-if's rows: when the nap would end, the next nap (or none) and bedtime's shift.
    func whatIfLines(_ preview: SleepWhatIf, daySleep: DaySleep?) -> [SleepPlanLine] {
        var lines = [
            SleepPlanLine(
                id: "sleepPlanWhatIfWake", title: t("Wakes"), value: Self.clockTime(preview.wakes),
                detail: t("\(duration(Double(preview.napMinutes) * 60)) nap"))
        ]
        if let nap = preview.nextNap {
            lines.append(napLine(nap, number: nextNapNumber(daySleep), id: "sleepPlanWhatIfNap"))
        } else {
            lines.append(SleepPlanLine(id: "sleepPlanWhatIfNap", title: t("No more naps today")))
        }
        if let bed = preview.bedtime {
            let shift = preview.bedtimeShiftMinutes
            let detail: String? =
                switch shift {
                case nil: nil
                case 0: t("unchanged")
                case let minutes? where minutes > 0: t("\(minutes) min later")
                case let minutes?: t("\(-minutes) min earlier")
                }
            lines.append(
                SleepPlanLine(
                    id: "sleepPlanWhatIfBedtime", title: t("Bedtime"),
                    value: timeWindow(bed.windowStart, bed.windowEnd), detail: detail))
        }
        return lines
    }

    /// The note under the nap-count picker: only when a picked count didn't fit, and not under the
    /// "No sleep logged" notice, which already says the plan is off (SWF-85 Q4).
    func napCountAdjustedNote(_ prediction: SleepPrediction, wanted: Int?) -> String? {
        guard prediction.napCountAdjusted, prediction.noSleepSince == nil, let wanted,
            let shown = prediction.plannedNapsToday
        else { return nil }
        return napCountAdjustedNote(wanted: wanted, shown: shown)
    }

    func napCountAdjustedNote(wanted: Int, shown: Int) -> String {
        wanted == 1
            ? t("1 nap doesn't fit today's wake windows, so the plan shows \(shown).")
            : t("\(wanted) naps don't fit today's wake windows, so the plan shows \(shown).")
    }

    /// The Bedtime menu's value: the chosen time, or "Auto, 19:45" with today's bedtime.
    func bedtimeTargetValue(_ minute: Int?, auto: Date?) -> String {
        minute.map(Self.clockMinute) ?? auto.map { t("Auto, \(Self.clockTime($0))") } ?? t("Auto")
    }

    /// The next nap or bedtime is well past and nothing was logged (SWF-59 D3): a fact, not a time.
    func noSleepSince(_ wake: Date) -> String { t("No sleep logged since \(Self.clockTime(wake))") }

    /// One line on why the plan looks the way it does: the most specific reason present.
    func sleepReason(_ reasons: [SleepAdjustmentReason]) -> String {
        let order: [SleepAdjustmentReason] = [
            .nightWaking, .bedtimeGuardrail, .shortPreviousNap, .longPreviousNap, .earlyMorningWake,
            .lateMorningWake, .learningBaseline, .youngInfantLowConfidence,
        ]
        return switch order.first(where: reasons.contains) ?? .typicalPattern {
        case .nightWaking: t("Night waking – the night continues")
        case .bedtimeGuardrail: t("Earlier bedtime instead of a late nap")
        case .shortPreviousNap: t("Earlier after a short nap")
        case .longPreviousNap: t("Later after a long nap")
        case .earlyMorningWake: t("Adjusted for an early morning")
        case .lateMorningWake: t("Adjusted for a late morning")
        case .learningBaseline: t("Still learning – based on age")
        case .youngInfantLowConfidence: t("Young babies vary a lot")
        case .typicalPattern: t("Follows the usual pattern")
        }
    }

    func confidence(_ confidence: SleepPredictionConfidence) -> String {
        switch confidence {
        case .low: t("Low")
        case .medium: t("Medium")
        case .high: t("High")
        }
    }

    func sampleDays(_ days: Int) -> String {
        days == 1 ? t("1 day of logs") : t("\(days) days of logs")
    }

    /// Under "Why these times?": "Based on 20 days of logs. Usually within 7 min.", the second sentence
    /// once there is an accuracy figure.
    func sleepPlanBasis(_ prediction: SleepPrediction) -> String {
        let days = prediction.sampleDays
        let basis = days == 1 ? t("Based on 1 day of logs.") : t("Based on \(days) days of logs.")
        guard let minutes = prediction.rollingMaeMinutes else { return basis }
        return "\(basis) \(t("Usually within \(minutes) min."))"
    }

    /// The rolling mean error of recent start predictions; shown from 7 days of logs.
    func accuracy(_ minutes: Int?) -> String {
        guard let minutes else { return t("Not enough logs yet") }
        return t("±\(minutes) min")
    }

    // MARK: Settings

    /// The iCloud sync row; a nil `status`: sync is off on this iPhone. "Up to date" only when iCloud
    /// works, was reached, and nothing waits to be sent.
    func syncStatus(_ status: CloudSyncManager.Status?, sending: Bool, unreachable: Bool) -> SyncStatusText {
        let unavailable = SyncStatusText(
            detail: t("iCloud is unavailable right now. Everything is saved on this iPhone."))
        return switch status {
        case nil: SyncStatusText(detail: t("Off on this iPhone"))
        case .starting: SyncStatusText(detail: t("Checking iCloud…"))
        case .available:
            if sending {
                SyncStatusText(value: t("Sending changes"))
            } else if unreachable {
                unavailable
            } else {
                SyncStatusText(value: t("Up to date"), isUpToDate: true)
            }
        case .noAccount: SyncStatusText(detail: t("Sign in to iCloud to sync & share"))
        case .restricted:
            SyncStatusText(detail: t("iCloud is restricted on this iPhone. Everything is saved on this iPhone."))
        case .temporarilyUnavailable: unavailable
        case .quotaExceeded:
            SyncStatusText(detail: t("iCloud storage is full. Everything is saved on this iPhone."))
        }
    }

    func caregiverRole(_ role: Caregiver.Role) -> String {
        switch role {
        case .you: t("You")
        case .owner: t("Owner")
        case .member: t("Shares this household")
        case .invited: t("Invited")
        }
    }

    func nightModeName(_ mode: NightModeSettings.Mode) -> String {
        switch mode {
        case .off: t("Off")
        case .always: t("Always on")
        case .atNight: t("At night")
        }
    }

    /// "22:00 to 06:00".
    func nightHours(_ window: NightWindow) -> String {
        t("\(Self.clockMinute(window.startMinute)) to \(Self.clockMinute(window.endMinute))")
    }

    /// The Sleep card on Settings › Night mode: made up and always the same night, so it shows neither the
    /// baby's sleep nor the time (SWF-183).
    func nightModeExample() -> SleepCardExample {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: hour, minute: minute))!
        }
        let start = at(0, 50)
        let now = at(3, 0)
        let wake = at(6, 30)
        let track = SleepTrack(
            start: start, now: now, windowStart: wake, windowEnd: wake, target: .wake, asleep: true)
        return SleepCardExample(
            columns: sleepColumns(runningSince: start, awakeSince: nil, track: track, now: now), track: track,
            stats: [
                SleepStat(kind: .night, label: t("Tonight"), value: sleepTotal(minutes: 430)),
                SleepStat(kind: .wakings, label: t("Waking"), value: "1"),
                SleepStat(kind: .stretch, label: t("Longest stretch"), value: sleepTotal(minutes: 300)),
            ])
    }

    // MARK: Sounds (SWF-74)

    func soundName(_ type: NoiseType) -> String {
        switch type {
        case .white: t("White")
        case .pink: t("Pink")
        case .brown: t("Brown")
        }
    }

    func noiseTitle(_ type: NoiseType) -> String {
        switch type {
        case .white: t("White noise")
        case .pink: t("Pink noise")
        case .brown: t("Brown noise")
        }
    }

    func timerLabel(_ option: NoiseTimerOption) -> String {
        guard let minutes = option.minutes else { return t("No timer") }
        return t("\(minutes) min")
    }

    /// The sound and what it's doing: "Brown noise, 42 min left", "…, fading out", "…, until you stop it",
    /// "…, paused" by a call, or "…, not playing".
    func soundStatus(_ type: NoiseType, status: NoisePlayer.Status, remaining: Int?) -> String {
        let title = noiseTitle(type)
        switch status {
        case .stopped: return t("\(title), not playing")
        case .interrupted: return t("\(title), paused")
        case .playing:
            guard let remaining else { return t("\(title), until you stop it") }
            if remaining <= Int(NoiseTimer.fadeDuration) { return t("\(title), fading out") }
            return t("\(title), \(soundTimeLeft(remaining)) left")
        }
    }

    /// Rounded up, so "1 min" shows until the sound stops.
    func soundTimeLeft(_ seconds: Int) -> String { t("\((seconds + 59) / 60) min") }
}
