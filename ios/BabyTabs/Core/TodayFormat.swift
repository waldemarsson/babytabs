import BabyTabsCore
import Foundation

/// A tile's preformatted status: the bold value and the muted line under it.
nonisolated struct TileStatus: Equatable, Sendable {
    var value: String
    var meta: String?
}

/// One row of Today's status block.
nonisolated struct StatusRow: Equatable, Sendable {
    var kind: TrackedKind
    /// What happened last and when; nil on a past day, which shows only totals.
    var status: TileStatus?
    /// The day's total over what it counts ("3h 10m" over "3 naps"); nil with nothing counted.
    var total: TileStatus?
    /// The icon's kind: feed is a breastfeed or a bottle.
    var icon: EventKind
    /// A running sleep or breastfeed fills the row with its color.
    var running = false
    /// Today's vitamin D dose is late.
    var warning = false

    /// VoiceOver says the kind's name from the icon only when the row has a status: a past day's
    /// row already shows the name as its text.
    var speaksKindName: Bool { status != nil }
}

/// The Sleep card's top line (SWF-78): icon, "Asleep"/"Awake", the bold elapsed time, "since 21:02".
nonisolated struct SleepCardHeader: Equatable, Sendable {
    var symbol: String
    var status: String
    var elapsed: String?
    var since: String?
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

/// The current day and its sleep so far.
nonisolated struct DaySleep: Equatable, Sendable {
    var day: BabyDay
    var totals: DailyTotals
}

/// One line of the Sleep plan sheet.
nonisolated struct SleepPlanLine: Equatable, Sendable {
    var id: String
    var title: String
    var value = ""
    var detail: String?
    var symbol: String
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

    /// Gregorian in the app's zone (Stockholm, or the device's with "Follow device timezone"), read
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

    /// Device-local by design: the greeting follows the reader's own hour.
    func greeting(_ now: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: now)
        if hour < 12 { return t("Good morning") }
        if hour < 18 { return t("Good afternoon") }
        return t("Good evening")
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

    /// The Feed tile's value for a finished feed; the icon names the method.
    func feedSummary(_ detail: EventDetail) -> String {
        guard case .breastfeed(_, let left, let right) = detail else { return t("Bottle") }
        return sides(left: left, right: right)
    }

    private func sides(left: Int, right: Int) -> String {
        let (first, firstMinutes, second, secondMinutes) = sortedBreastSides(left: left, right: right)
        return "\(first)\(firstMinutes)/\(second)\(secondMinutes)"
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

    func breastfeedTotal(minutes: Int) -> String { t("Total \(duration(Double(minutes) * 60))") }

    /// "Switch to Right"; `side` is the one switched to.
    func switchTo(_ side: BreastSide) -> String {
        let label = sideLabel(side)
        return t("Switch to \(language == "sv" ? label.lowercased() : label)")
    }

    /// A side tile's caption in the running drawer. `running`: a segment is open; `current`: the tile
    /// is its side, or the side that was paused.
    func sideTileCaption(running: Bool, current: Bool) -> String {
        switch (running, current) {
        case (true, true): t("Feeding")
        case (true, false): t("Tap to switch")
        case (false, true): t("Paused")
        case (false, false): t("Tap to resume")
        }
    }

    /// VoiceOver's label for a side tile: "Left, 5 min, Feeding", "Right, 0 min, Switch to Right".
    func sideTileLabel(_ side: BreastSide, minutes: Int, paused: Bool, current: Bool) -> String {
        let spoken = paused || current ? sideTileCaption(running: !paused, current: current) : switchTo(side)
        return "\(sideLabel(side)), \(duration(Double(minutes) * 60)), \(spoken)"
    }

    func startSide(_ side: BreastSide) -> String { side == .left ? t("Start Left") : t("Start Right") }

    /// The confirmation's line, the same as the finished entry's timeline row.
    func savedBreastfeed(durationMinutes: Int, leftMinutes: Int, rightMinutes: Int) -> String {
        eventDescription(
            .breastfeed(durationMinutes: durationMinutes, leftMinutes: leftMinutes, rightMinutes: rightMinutes))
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

    /// Breast minutes and bottle millilitres share a line but are never added.
    func feedTotal(_ totals: DailyTotals) -> String {
        let breast = totals.breastfeedMinutes > 0 ? duration(Double(totals.breastfeedMinutes) * 60) : nil
        let bottle = totals.bottleMl > 0 ? t("\(totals.bottleMl) ml") : nil
        if let breast, let bottle { return t("\(breast) · \(bottle)") }
        return breast ?? bottle ?? t("—")
    }

    func diaperBreakdown(_ counts: DiaperCounts) -> String {
        counts.empty > 0
            ? t("\(counts.pee) pee · \(counts.poop) poop · \(counts.empty) dry")
            : t("\(counts.pee) pee · \(counts.poop) poop")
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

    /// The row's substance (the icon names the kind).
    func eventDescription(_ detail: EventDetail) -> String {
        switch detail {
        case .sleep(let minutes):
            return duration(Double(minutes) * 60)
        case .bottle(let amountMl):
            return t("\(amountMl) ml")
        case .breastfeed(let minutes, let left, let right):
            let (first, firstMinutes, second, secondMinutes) = sortedBreastSides(left: left, right: right)
            return t("\(duration(Double(minutes) * 60)) · \(first)\(firstMinutes)/\(second)\(secondMinutes)")
        case .diaper(let type, let size):
            return diaperType(type, size: size)
        case .vitaminD(let drops):
            return t("\(drops) drops")
        }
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

    func sleepGroupDescription(totalMinutes: Int, count: Int) -> String {
        t("\(duration(Double(totalMinutes) * 60)) · \(count) sleeps")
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

    /// The Babies list's line (PWA `formatBirthDate` + `formatBabyAge`): "Born Jul 1, 2026 · 5mo 1w".
    func born(birthDate: String, now: Date) -> String {
        guard let day = Self.utcDate(birthDate) else { return birthDate }
        let date = day.formatted(
            Date.FormatStyle(locale: locale, calendar: Self.utc, timeZone: Self.utc.timeZone).month(.abbreviated).day()
                .year())
        return t("Born \(date) · \(babyAge(birthDate: birthDate, now: now))")
    }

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

    func sleepingSubtitle(_ start: Date, now: Date) -> String { t("Started \(elapsedSince(start, now: now)) ago") }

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

    // MARK: Tiles

    /// A running breastfeed's side wins over the last finished feed.
    func feedTile(active: ActiveBreastfeed?, lastFeed: LastFeed?, now: Date) -> TileStatus {
        if let active {
            return TileStatus(value: sideLabel(active.currentSide), meta: activeFeedStatus(active, now: now))
        }
        if let lastFeed {
            return TileStatus(value: feedSummary(lastFeed.detail), meta: relativeTime(lastFeed.at, now: now))
        }
        return TileStatus(value: t("Not yet"))
    }

    func diaperTile(_ last: DiaperSummary?, now: Date) -> TileStatus {
        guard let last else { return TileStatus(value: t("Not yet")) }
        return TileStatus(value: diaperType(last.diaperType, size: last.size), meta: relativeTime(last.at, now: now))
    }

    /// Taken: who gave it and when (just the time without a name); else "Not given" (plus "Missed yesterday" when appropriate).
    func vitaminDTile(_ dose: VitaminDSummary?, pending: Bool = false, missedYesterday: Bool = false) -> TileStatus {
        if pending { return TileStatus(value: t("Logging…")) }
        guard let dose else {
            return TileStatus(value: t("Not given"), meta: missedYesterday ? t("Missed yesterday") : nil)
        }
        let at = Self.clockTime(dose.at)
        guard let name = dose.loggedByName, !name.isEmpty else { return TileStatus(value: at) }
        return TileStatus(value: name, meta: at)
    }

    // MARK: Status list

    /// Today's status block (SWF-57): one row per kind, what happened last and the day's total. A
    /// past day keeps only the kinds with a total, without the "now" status.
    func statusRows(
        _ model: TodayViewModel, preferences: HouseholdPreferences?, isToday: Bool, now: Date,
        nightWindow: NightWindow, vitaminDLate: Bool = false, missedVitaminDYesterday: Bool = false,
        vitaminDPending: Bool = false
    ) -> [StatusRow] {
        // Past-day totals never tick: they are computed as of the fetch.
        let totals = TodayRules.buildDailyTotals(
            model.events, now: isToday ? now : model.fetchedAt, nightWindow: nightWindow)
        let totalKinds = TodayRules.summaryRowKinds(totals, diaperCounts: model.diaperCounts, preferences: preferences)
        let running =
            isToday
            ? RunningSessions(sleep: model.runningSleepStartedAt != nil, feed: model.activeBreastfeed != nil)
            : RunningSessions(sleep: false, feed: false)
        return TodayRules.statusRowKinds(preferences, running: running, totalKinds: totalKinds, isToday: isToday).map {
            kind in
            switch kind {
            case .sleep:
                // A past day's totals only: today's sleep is on the Sleep card (SWF-78).
                return StatusRow(
                    kind: kind,
                    total: totalKinds.contains(.sleep)
                        ? TileStatus(value: sleepTotal(minutes: totals.sleepMinutes), meta: sleepMeta(totals))
                        : nil,
                    icon: .sleep
                )
            case .feed:
                // A past day's feeds are the whole day's, in the breastfeed color as the summary had.
                let breast = !isToday || model.activeBreastfeed != nil || model.lastFeed?.detail.kind == .breastfeed
                return StatusRow(
                    kind: kind,
                    status: isToday
                        ? feedTile(active: model.activeBreastfeed, lastFeed: model.lastFeed, now: now) : nil,
                    total: totalKinds.contains(.feed)
                        ? TileStatus(value: feedTotal(totals), meta: feeds(totals.feedCount)) : nil,
                    icon: breast ? .breastfeed : .bottle, running: running.feed
                )
            case .diaper:
                return StatusRow(
                    kind: kind,
                    status: isToday ? diaperTile(model.lastDiaper, now: now) : nil,
                    total: totalKinds.contains(.diapers)
                        ? TileStatus(value: String(model.diaperCounts.total), meta: diaperBreakdown(model.diaperCounts))
                        : nil,
                    icon: .diaper
                )
            case .vitaminD:
                return StatusRow(
                    kind: kind,
                    status: vitaminDTile(
                        model.vitaminD, pending: vitaminDPending, missedYesterday: missedVitaminDYesterday),
                    icon: .vitaminD, warning: model.vitaminD == nil && vitaminDLate
                )
            }
        }
    }

    // MARK: Sleep card

    /// Running sleep: "Asleep" and its length; else "Awake" and the time since; else "Not yet".
    func sleepCardHeader(runningSince: Date?, awakeSince: Date?, now: Date) -> SleepCardHeader {
        if let runningSince { return header("moon.fill", t("Asleep"), since: runningSince, now: now) }
        if let awakeSince { return header("sun.max.fill", t("Awake"), since: awakeSince, now: now) }
        return SleepCardHeader(symbol: "moon.zzz", status: t("Not yet"))
    }

    private func header(_ symbol: String, _ status: String, since: Date, now: Date) -> SleepCardHeader {
        SleepCardHeader(
            symbol: symbol, status: status, elapsed: elapsedSince(since, now: now),
            since: t("since \(Self.clockTime(since))"))
    }

    /// Under the track, right: "Wake 07:10–08:10 · In 9h 23m".
    func sleepTrackLabel(_ track: SleepTrack) -> String {
        let target =
            switch track.target {
            case .wake: t("Wake")
            case .nap: t("Next nap")
            case .bedtime: t("Bedtime")
            }
        return
            "\(target) \(timeWindow(track.windowStart, track.windowEnd)) · \(windowStatus(track.windowStart, track.windowEnd, now: track.now))"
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

    /// Settings › Display & time: which zone times use (SWF-71 AC7, D6).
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

    /// The Sleep plan's line for the current day: "Since bedtime" and the split, nil before any sleep.
    func sleepPlanDay(_ sleep: DaySleep?) -> (label: String, split: String)? {
        guard let sleep, sleep.totals.sleepCount > 0 else { return nil }
        return (sinceLabel(sleep.day), sleepSplit(sleep.totals))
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

    /// The P25–P75 nap length.
    func napLength(_ nap: PredictedNap) -> String {
        let low = duration(Double(nap.durationMinMinutes) * 60)
        let high = duration(Double(nap.durationMaxMinutes) * 60)
        return low == high ? low : "\(low)–\(high)"
    }

    /// The Sleep plan's lines, top to bottom: a no-sleep notice, the wake, the naps, "No more naps
    /// today" when nothing else is left, then bedtime.
    func sleepPlanLines(_ prediction: SleepPrediction) -> [SleepPlanLine] {
        var lines: [SleepPlanLine] = []
        if let since = prediction.noSleepSince {
            lines.append(SleepPlanLine(id: "sleepPlanNoSleepSince", title: noSleepSince(since), symbol: "moon.zzz"))
        }
        // Night sleep and a night waking both lead with the morning wake.
        if let wake = prediction.expectedWake {
            lines.append(
                SleepPlanLine(
                    id: "sleepPlanWake", title: prediction.state == .asleep ? t("Expected wake") : t("Morning wake"),
                    value: timeWindow(wake.windowStart, wake.windowEnd), symbol: "sun.horizon"))
        }
        let naps = (prediction.nextNap.map { [$0] } ?? []) + prediction.remainingNaps
        for (index, nap) in naps.enumerated() {
            lines.append(
                SleepPlanLine(
                    id: "sleepPlanNap-\(index)",
                    title: index == 0 && prediction.nextNap != nil ? t("Next nap") : t("Later nap"),
                    value: timeWindow(nap.windowStart, nap.windowEnd), detail: t("Length \(napLength(nap))"),
                    symbol: "moon.zzz"))
        }
        if naps.isEmpty && prediction.state == .awake && prediction.expectedWake == nil
            && prediction.noSleepSince == nil
        {
            lines.append(SleepPlanLine(id: "sleepPlanNoNaps", title: t("No more naps today"), symbol: "moon.zzz"))
        }
        if let bed = prediction.projectedBedtime {
            lines.append(
                SleepPlanLine(
                    id: "sleepPlanBedtime", title: t("Bedtime"), value: timeWindow(bed.windowStart, bed.windowEnd),
                    symbol: "bed.double"))
        }
        return lines
    }

    // MARK: Sleep plan day and controls (SWF-72)

    /// The day strip as one VoiceOver sentence: "Slept 7h 10m since bedtime. Next nap 14:45. Bedtime 19:30."
    func sleepPlanDayLabel(_ prediction: SleepPrediction, daySleep: DaySleep?) -> String {
        var parts: [String] = []
        if let daySleep, daySleep.totals.sleepMinutes > 0 {
            let length = duration(Double(daySleep.totals.sleepMinutes) * 60)
            parts.append(
                daySleep.day.hasBedtime
                    ? t("Slept \(length) since bedtime.")
                    : t("Slept \(length) since \(Self.clockTime(daySleep.day.start))."))
        }
        if prediction.state == .asleep || prediction.state == .nightSleep, let wake = prediction.expectedWake {
            parts.append(t("Expected wake \(Self.clockTime(wake.pointEstimate))."))
        } else if let nap = prediction.nextNap {
            parts.append(t("Next nap \(Self.clockTime(nap.pointEstimate))."))
        }
        if let bed = prediction.projectedBedtime {
            parts.append(t("Bedtime \(Self.clockTime(bed.pointEstimate))."))
        }
        return parts.joined(separator: " ")
    }

    /// A Compare row's title: "Auto (3)" or "2 naps".
    func comparePlanTitle(_ overrides: SleepPlanOverrides, planned: Int?) -> String {
        guard let count = overrides.napCount else { return planned.map { t("Auto (\($0))") } ?? t("Auto") }
        return count == 1 ? t("1 nap") : t("\(count) naps")
    }

    /// "next nap ~14:45 · 2 more naps · bed 19:30".
    func comparePlanSummary(_ summary: SleepPlanSummary) -> String {
        var parts: [String] = []
        if let next = summary.next {
            let time = Self.clockTime(next)
            parts.append(summary.nextIsWake ? t("wake ~\(time)") : t("next nap ~\(time)"))
        }
        let more: String =
            switch summary.moreNaps {
            case 0: t("no more naps")
            case 1: t("1 more nap")
            default: t("\(summary.moreNaps) more naps")
            }
        parts.append(more)
        if let bed = summary.bedtime { parts.append(t("bed \(Self.clockTime(bed))")) }
        return parts.joined(separator: " · ")
    }

    /// What-if's rows: when the nap would end, the next nap (or none) and bedtime's shift.
    func whatIfLines(_ preview: SleepWhatIf) -> [SleepPlanLine] {
        var lines = [
            SleepPlanLine(
                id: "sleepPlanWhatIfWake", title: t("Wakes"), value: Self.clockTime(preview.wakes),
                detail: t("\(duration(Double(preview.napMinutes) * 60)) nap"), symbol: "sun.horizon")
        ]
        if let nap = preview.nextNap {
            lines.append(
                SleepPlanLine(
                    id: "sleepPlanWhatIfNap", title: t("Next nap"), value: timeWindow(nap.windowStart, nap.windowEnd),
                    detail: t("Length \(napLength(nap))"), symbol: "moon.zzz"))
        } else {
            lines.append(SleepPlanLine(id: "sleepPlanWhatIfNap", title: t("No more naps today"), symbol: "moon.zzz"))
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
                    value: timeWindow(bed.windowStart, bed.windowEnd),
                    detail: detail, symbol: "bed.double"))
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

    /// The Target bedtime menu's value: the chosen time, or "Auto · 19:45" with today's bedtime.
    func bedtimeTargetValue(_ minute: Int?, auto: Date?) -> String {
        minute.map(Self.clockMinute) ?? auto.map { t("Auto · \(Self.clockTime($0))") } ?? t("Auto")
    }

    /// The next nap or bedtime is well past and nothing was logged (SWF-59 D3): a fact, not a time.
    func noSleepSince(_ wake: Date) -> String { t("No sleep logged since \(Self.clockTime(wake))") }

    /// Calm on purpose (spec D2): never "overdue", only where the window stands.
    func windowStatus(_ start: Date, _ end: Date, now: Date) -> String {
        // No-break spaces keep "Om 2 h 04 min" whole when the track label wraps (Swedish, large text).
        if now < start {
            return t("In \(duration(start.timeIntervalSince(now)))").replacingOccurrences(of: " ", with: "\u{00A0}")
        }
        return now <= end ? t("Window open") : t("Past typical window")
    }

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

    /// The rolling mean error of recent start predictions; shown from 7 days of logs.
    func accuracy(_ minutes: Int?) -> String {
        guard let minutes else { return t("Not enough logs yet") }
        return t("±\(minutes) min")
    }

    // MARK: Settings

    /// The iCloud sync row's line; nil: sync is off on this iPhone.
    func syncStatusDetail(_ status: CloudSyncManager.Status?) -> String {
        switch status {
        case nil: t("Off on this iPhone")
        case .starting: t("Checking iCloud…")
        case .available: t("On. Changes reach every caregiver within seconds.")
        case .noAccount: t("Sign in to iCloud to sync & share")
        case .restricted: t("iCloud is restricted on this iPhone. Everything is saved on this iPhone.")
        case .temporarilyUnavailable: t("iCloud is unavailable right now. Everything is saved on this iPhone.")
        case .quotaExceeded: t("iCloud storage is full. Everything is saved on this iPhone.")
        }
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
        guard let minutes = option.minutes else { return t("Off") }
        return t("\(minutes) min")
    }

    /// The Sounds sheet's subtitle: "Playing · stops at 21:42", "Playing", "Paused" or "Not playing".
    func soundsSubtitle(playing: Bool, paused: Bool, endDate: Date?) -> String {
        if playing {
            guard let endDate else { return t("Playing") }
            return t("Playing · stops at \(Self.clockTime(endDate))")
        }
        return paused ? t("Paused") : t("Not playing")
    }

    /// The sound and what it's doing: "Brown noise · 42 min left", "… · fading out", "… · plays until
    /// stopped", or the sound and its timer while stopped ("Brown noise · 30 min").
    func soundStatus(_ type: NoiseType, playing: Bool, timer: NoiseTimerOption, remaining: Int?) -> String {
        let title = noiseTitle(type)
        guard playing else { return t("\(title) · \(timerLabel(timer))") }
        guard let remaining else { return t("\(title) · plays until stopped") }
        if remaining <= Int(NoiseTimer.fadeDuration) { return t("\(title) · fading out") }
        // Rounded up, so "1 min left" shows until the fade starts.
        let minutes = (remaining + 59) / 60
        return t("\(title) · \(duration(TimeInterval(minutes * 60))) left")
    }
}
