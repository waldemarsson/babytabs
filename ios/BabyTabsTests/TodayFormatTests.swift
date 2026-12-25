import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

// Ports the cases of frontend/src/lib/format.test.ts for the formatters Today uses, in English and
// Swedish (copy from frontend/src/lib/i18n/locales/{en,sv}.ts). The scheme runs tests in
// Pacific/Auckland, so anything pinned to Stockholm that leaks the device zone fails here.

private func d(_ iso: String) -> Date { APIDate.parse(iso)! }
private let en = TodayFormat(language: "en")
private let sv = TodayFormat(language: "sv")
private let minute: TimeInterval = 60

@Suite struct FormatDurationTests {
    @Test(arguments: [
        (0, "0 min"), (55, "55 min"), (60, "1h"), (120, "2h"), (84, "1h 24m"), (61, "1h 01m"),
    ])
    func formats(minutes: Int, expected: String) {
        #expect(en.duration(Double(minutes) * minute) == expected)
    }

    @Test func clampsANegativeDurationToZero() {
        #expect(en.duration(-5 * minute) == "0 min")
    }

    @Test func roundsToTheNearestMinute() {
        #expect(en.duration(90) == "2 min")
    }

    @Test func swedishUnits() {
        #expect(sv.duration(55 * minute) == "55 min")
        #expect(sv.duration(180 * minute) == "3 h")
        #expect(sv.duration(84 * minute) == "1 h 24 min")
    }

    @Test func measuresBackFromNow() {
        #expect(en.elapsedSince(d("2026-07-30T12:36:00Z"), now: d("2026-07-30T14:00:00Z")) == "1h 24m")
    }

    @Test func addsTheAgoSuffix() {
        #expect(en.relativeTime(d("2026-07-30T13:05:00Z"), now: d("2026-07-30T14:00:00Z")) == "55 min ago")
        #expect(sv.relativeTime(d("2026-07-30T13:05:00Z"), now: d("2026-07-30T14:00:00Z")) == "55 min sedan")
    }
}

@Suite struct FormatClockTimeTests {
    @Test(arguments: [
        ("2026-07-30T12:05:00Z", "14:05"),  // summer
        ("2026-01-15T12:05:00Z", "13:05"),  // winter
        ("2026-03-29T00:59:00Z", "01:59"),  // spring forward
        ("2026-03-29T01:00:00Z", "03:00"),
        ("2026-07-30T22:05:00Z", "00:05"),  // midnight is 00, not 24
        ("2026-01-15T23:00:00Z", "00:00"),
        ("2026-10-25T00:30:00Z", "02:30"),  // both passes through the repeated hour
        ("2026-10-25T01:30:00Z", "02:30"),
    ])
    func stockholm24Hour(at: String, expected: String) {
        #expect(TodayFormat.clockTime(d(at)) == expected)
    }
}

@Suite struct GreetingTests {
    // Device-local by design, like the PWA's: the reader's own hour.
    private static let auckland: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        return calendar
    }()

    @Test(arguments: [
        (6, 0, "Good morning"), (11, 59, "Good morning"), (12, 0, "Good afternoon"), (17, 59, "Good afternoon"),
        (18, 0, "Good evening"),
    ])
    func greets(hour: Int, minute: Int, expected: String) {
        let now = Self.auckland.date(from: DateComponents(year: 2026, month: 7, day: 30, hour: hour, minute: minute))!
        #expect(en.greeting(now, calendar: Self.auckland) == expected)
    }

    @Test func swedish() {
        let now = Self.auckland.date(from: DateComponents(year: 2026, month: 7, day: 30, hour: 19))!
        #expect(sv.greeting(now, calendar: Self.auckland) == "God kväll")
    }
}

@Suite struct FeedAndDiaperFormatTests {
    @Test func putsTheLongerSideFirst() {
        #expect(en.sortedBreastSides(left: 10, right: 8) == ("L", 10, "R", 8))
        #expect(en.sortedBreastSides(left: 8, right: 10) == ("R", 10, "L", 8))
        #expect(en.sortedBreastSides(left: 9, right: 9) == ("L", 9, "R", 9))
        #expect(sv.sortedBreastSides(left: 8, right: 10) == ("H", 10, "V", 8))
    }

    @Test func feedSummaryLeavesTheMethodToTheIcon() {
        #expect(en.feedSummary(.bottle(amountMl: 90)) == "Bottle")
        #expect(en.feedSummary(.breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8)) == "L10/R8")
        #expect(sv.feedSummary(.bottle(amountMl: 90)) == "Flaska")
    }

    @Test(arguments: [
        (DiaperType.pee, DiaperSize?.some(.small), "Pee, small", "Kiss, liten"),
        (.pee, .large, "Pee, large", "Kiss, stor"),
        (.poop, .small, "Poop, small", "Bajs, liten"),
        (.poop, .large, "Poop, large", "Bajs, stor"),
        (.both, .small, "Both, small", "Båda, liten"),
        (.both, .large, "Both, large", "Båda, stor"),
        (.empty, nil, "Dry", "Torr"),
    ])
    func diaperType(type: DiaperType, size: DiaperSize?, english: String, swedish: String) {
        #expect(en.diaperType(type, size: size) == english)
        #expect(sv.diaperType(type, size: size) == swedish)
    }

    @Test func diaperBreakdown() {
        #expect(en.diaperBreakdown(DiaperCounts(total: 8, pee: 5, poop: 3, empty: 0)) == "5 pee · 3 poop")
        #expect(en.diaperBreakdown(DiaperCounts(total: 10, pee: 5, poop: 3, empty: 2)) == "5 pee · 3 poop · 2 dry")
        #expect(sv.diaperBreakdown(DiaperCounts(total: 10, pee: 5, poop: 3, empty: 2)) == "5 kiss · 3 bajs · 2 torra")
    }
}

@Suite struct FormatTotalsTests {
    @Test func sleepTotal() {
        #expect(en.sleepTotal(minutes: 402) == "6h 42m")
        #expect(en.sleepTotal(minutes: 45) == "45 min")
        #expect(en.sleepTotal(minutes: 0) == "—")
    }

    @Test func feedTotal() {
        #expect(en.feedTotal(DailyTotals(breastfeedMinutes: 65, bottleMl: 180)) == "1h 05m · 180 ml")
        #expect(en.feedTotal(DailyTotals(breastfeedMinutes: 65)) == "1h 05m")
        #expect(en.feedTotal(DailyTotals(bottleMl: 180)) == "180 ml")
        #expect(en.feedTotal(DailyTotals(feedCount: 1)) == "—")
        #expect(sv.feedTotal(DailyTotals(breastfeedMinutes: 65, bottleMl: 180)) == "1 h 05 min · 180 ml")
    }

    /// AC6: night sleep reads as night; naps keep the nap count.
    @Test func sleepMetaSplitsNightFromNaps() {
        let mixed = DailyTotals(sleepMinutes: 430, sleepCount: 3, nightMinutes: 370, napMinutes: 60, napCount: 2)
        let nightOnly = DailyTotals(sleepMinutes: 370, sleepCount: 1, nightMinutes: 370)
        let napsOnly = DailyTotals(sleepMinutes: 60, sleepCount: 2, napMinutes: 60, napCount: 2)
        #expect(en.sleepMeta(mixed) == "6h\u{00A0}10m night · 2 naps 1h")
        #expect(en.sleepMeta(nightOnly) == "night")
        #expect(en.sleepMeta(napsOnly) == "2 naps")
        #expect(sv.sleepMeta(mixed) == "6\u{00A0}h\u{00A0}10\u{00A0}min natt · 2 tupplurar 1\u{00A0}h")
        #expect(sv.sleepMeta(nightOnly) == "natt")
        #expect(sv.sleepMeta(napsOnly) == "2 tupplurar")
    }

    /// AC7: the confirmation title follows the night rule.
    @Test func savedSleepTitleFollowsTheNightRule() {
        let napStart = d("2026-11-20T12:00:00Z")  // 13:00 Stockholm
        let nightStart = d("2026-11-20T20:30:00Z")  // 21:30 Stockholm
        #expect(
            en.savedSleepTitle(startedAt: napStart, endedAt: napStart + 40 * minute, nightWindow: .default)
                == "Nap logged")
        #expect(
            en.savedSleepTitle(startedAt: nightStart, endedAt: d("2026-11-21T05:00:00Z"), nightWindow: .default)
                == "Night sleep logged")
        #expect(
            sv.savedSleepTitle(startedAt: napStart, endedAt: napStart + 40 * minute, nightWindow: .default)
                == "Tupplur loggad")
        #expect(
            sv.savedSleepTitle(startedAt: nightStart, endedAt: d("2026-11-21T05:00:00Z"), nightWindow: .default)
                == "Nattsömn loggad")
    }

    /// SWF-71 AC4: a parent's night/nap call names the confirmation.
    @Test func savedSleepTitleFollowsTheParentsCall() {
        let napStart = d("2026-11-20T12:00:00Z")  // 13:00 Stockholm
        #expect(
            en.savedSleepTitle(
                startedAt: napStart, endedAt: napStart + 40 * minute, kind: .night, nightWindow: .default)
                == "Night sleep logged")
        let late = d("2026-11-20T21:30:00Z")  // 22:30 Stockholm
        #expect(
            en.savedSleepTitle(startedAt: late, endedAt: late + 30 * minute, kind: .nap, nightWindow: .default)
                == "Nap logged")
    }

    /// SWF-114 AC5: the sleep sheets' top line and both confirmations use the baby's night window.
    @Test func sleepSummaryAndTitleFollowTheBabysNightWindow() throws {
        let early = try #require(NightWindow(startMinute: 19 * 60, endMinute: 8 * 60))
        let start = d("2026-11-21T05:10:00Z")  // 06:10 Stockholm
        let end = d("2026-11-21T07:00:00Z")  // 08:00
        #expect(
            en.sleepSummary(startedAt: start, endedAt: end, kind: nil, nightWindow: early)
                == TileStatus(value: "1h 50m", meta: "Night sleep"))
        #expect(
            en.sleepSummary(startedAt: start, endedAt: end, kind: nil, nightWindow: .default)
                == TileStatus(value: "1h 50m", meta: "Nap"))
        #expect(en.savedSleepTitle(startedAt: start, endedAt: end, nightWindow: early) == "Night sleep logged")
        #expect(en.savedSleepTitle(startedAt: start, endedAt: end, nightWindow: .default) == "Nap logged")
    }

    /// SWF-172 AC6: nap or night with the length, following the times and the switch.
    @Test func sleepSummaryNamesNapOrNight() {
        let napStart = d("2026-11-20T11:10:00Z")  // 12:10 Stockholm
        let napEnd = napStart + 45 * minute
        let nightStart = d("2026-11-20T21:00:00Z")  // 22:00 Stockholm
        #expect(
            en.sleepSummary(startedAt: napStart, endedAt: napEnd, kind: nil, nightWindow: .default)
                == TileStatus(value: "45 min", meta: "Nap"))
        #expect(
            sv.sleepSummary(startedAt: napStart, endedAt: napEnd, kind: .night, nightWindow: .default)
                == TileStatus(value: "45 min", meta: "Nattsömn"))
        #expect(
            sv.sleepSummary(
                startedAt: nightStart, endedAt: d("2026-11-21T05:10:00Z"), kind: nil, nightWindow: .default)
                == TileStatus(value: "8 h 10 min", meta: "Nattsömn"))
        #expect(
            en.sleepSummary(startedAt: napStart, endedAt: napStart, kind: nil, nightWindow: .default).value == "—")
    }

    @Test func napsAndFeeds() {
        #expect(en.naps(1) == "1 nap" && en.naps(3) == "3 naps")
        #expect(en.feeds(1) == "1 feed" && en.feeds(4) == "4 feeds")
        #expect(sv.naps(1) == "1 tupplur" && sv.naps(3) == "3 tupplurar")
        #expect(sv.feeds(1) == "1 matning" && sv.feeds(4) == "4 matningar")
    }
}

@Suite struct FormatBabyAgeTests {
    /// Noon in Stockholm on a calendar date (10:00Z in summer, 11:00Z in winter; both noon-ish).
    private func noon(_ date: String) -> Date { d("\(date)T10:00:00Z") }

    @Test(arguments: [
        ("2026-07-30", "Newborn"), ("2026-07-31", "1d"), ("2026-08-12", "13d"), ("2026-08-13", "2w"),
        ("2026-08-15", "2w 2d"), ("2026-10-29", "13w"), ("2026-10-30", "3mo"), ("2026-12-14", "4mo 2w"),
        ("2027-07-25", "11mo 3w"), ("2027-07-30", "12mo"), ("2028-07-29", "23mo 4w"), ("2028-07-30", "2y"),
        ("2028-11-30", "2y 4mo"),
    ])
    func ladder(onDate: String, expected: String) {
        #expect(en.babyAge(birthDate: "2026-07-30", on: onDate) == expected)
        #expect(en.babyAge(birthDate: "2026-07-30", now: noon(onDate)) == expected)
    }

    @Test func survivesAShortAnniversaryMonth() {
        #expect(en.babyAge(birthDate: "2026-08-31", on: "2027-03-01") == "6mo")
    }

    @Test func noAgeBeforeBirthButNewbornForAFutureBirthDateToday() {
        #expect(en.babyAge(birthDate: "2026-07-30", on: "2026-07-29") == nil)
        #expect(en.babyAge(birthDate: "2026-08-30", now: noon("2026-07-30")) == "Newborn")
    }

    @Test func usesTheStockholmDayNotTheDeviceOrUTCDay() {
        // 15:00 Stockholm on the 30th, already the 31st in Auckland.
        #expect(en.babyAge(birthDate: "2026-07-30", now: d("2026-07-30T13:00:00Z")) == "Newborn")
        // 00:30 Stockholm on the 31st, still the 30th in UTC.
        #expect(en.babyAge(birthDate: "2026-07-30", now: d("2026-07-30T22:30:00Z")) == "1d")
    }

    @Test func swedish() {
        #expect(sv.babyAge(birthDate: "2026-07-30", on: "2026-07-30") == "Nyfödd")
        #expect(sv.babyAge(birthDate: "2026-07-30", on: "2026-08-12") == "13 d")
        #expect(sv.babyAge(birthDate: "2026-07-30", on: "2026-08-15") == "2 v 2 d")
        #expect(sv.babyAge(birthDate: "2026-07-30", on: "2026-12-14") == "4 mån 2 v")
        #expect(sv.babyAge(birthDate: "2026-07-30", on: "2028-11-30") == "2 år 4 mån")
        #expect(sv.babyAge(birthDate: "2026-07-30", on: "2026-10-03") == "9 v 2 d")
    }
}

@Suite struct FormatTimelineTests {
    private func event(_ detail: EventDetail = .sleep(durationMinutes: 90), endedAt: String?) -> TimelineEvent {
        TimelineEvent(
            id: "e1", at: d("2026-07-30T12:00:00Z"), endedAt: endedAt.map(d), detail: detail, loggedByInitial: "A")
    }

    @Test(arguments: [
        (EventDetail.sleep(durationMinutes: 90), "1h 30m", "1 h 30 min"),
        (.bottle(amountMl: 90), "90 ml", "90 ml"),
        (.breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8), "18 min · L10/R8", "18 min · V10/H8"),
        (.diaper(.poop, size: .large), "Poop, large", "Bajs, stor"),
        (.vitaminD(drops: 5), "5 drops", "5 droppar"),
    ])
    func describesWithoutNaming(detail: EventDetail, english: String, swedish: String) {
        #expect(en.eventDescription(detail) == english)
        #expect(sv.eventDescription(detail) == swedish)
    }

    /// SWF-173 A5: a day opened later, or the current one once its night is over, marks what crosses its
    /// calendar date; tonight's rows and an evening's don't.
    @Test func marksWhatCrossesTheDaysDate() {
        let night = (d("2026-07-30T17:30:00Z"), d("2026-07-31T04:30:00Z"))
        let day = BabyDay(date: "2026-07-31", start: night.0)
        #expect(
            en.timelineSubline(at: night.0, endedAt: night.1, day: day, today: "2026-07-31")
                == "prev. day · until 06:30")
        #expect(
            sv.timelineSubline(at: night.0, endedAt: nil, day: day, today: "2026-08-04") == "dagen innan")
        // A nap from 23:40 to 00:20 on a day without a night.
        let late = (d("2026-07-31T21:40:00Z"), d("2026-07-31T22:20:00Z"))
        #expect(
            en.timelineSubline(at: late.0, endedAt: late.1, day: day, today: "2026-08-01") == "until 00:20 · into today"
        )
        #expect(
            en.timelineSubline(at: late.0, endedAt: late.1, day: day, today: "2026-08-04")
                == "until 00:20 · into next day")
        let tonight = BabyDay(date: "2026-07-31", start: night.0, isTonight: true)
        #expect(en.timelineSubline(at: night.0, endedAt: night.1, day: tonight, today: "2026-07-31") == "until 06:30")
        // During the evening the current day already has tomorrow's date.
        #expect(en.timelineSubline(at: night.0, endedAt: nil, day: day, today: "2026-07-30") == nil)
    }

    @Test func eventTimeShapes() {
        #expect(en.eventTime(event(endedAt: "2026-07-30T13:30:00Z")) == "14:00–15:30")
        #expect(en.eventTime(event(endedAt: nil)) == "14:00 –")
        #expect(
            en.eventTime(event(.breastfeed(durationMinutes: 10, leftMinutes: 10, rightMinutes: 0), endedAt: nil))
                == "14:00 –")
        #expect(
            en.eventTime(
                event(
                    .breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8), endedAt: "2026-07-30T12:18:00Z")
            ) == "14:00–14:18")
    }

    @Test(arguments: [EventDetail.bottle(amountMl: 90), .diaper(.pee, size: .small), .vitaminD(drops: 5)])
    func instantKindsAreABareTime(detail: EventDetail) {
        #expect(en.eventTime(event(detail, endedAt: "2026-07-30T12:00:00Z")) == "14:00")
    }

    @Test func sleepGroups() {
        #expect(en.sleepGroupTime(at: d("2026-07-30T13:00:00Z"), endedAt: d("2026-07-30T13:40:00Z")) == "15:00–15:40")
        #expect(en.sleepGroupTime(at: d("2026-07-30T13:00:00Z"), endedAt: nil) == "15:00 –")
        #expect(en.sleepGroupDescription(totalMinutes: 30, count: 2) == "30 min · 2 sleeps")
        #expect(sv.sleepGroupDescription(totalMinutes: 30, count: 2) == "30 min · 2 sömnpass")
    }
}

@Suite struct DayLabelTests {
    private func current(_ date: String, tonight: Bool = false) -> BabyDay {
        BabyDay(date: date, start: d("2026-01-01T00:00:00Z"), isTonight: tonight)
    }

    @Test func namesTodayAndYesterday() {
        let day = current("2026-12-04")
        #expect(en.dayLabel("2026-12-04", current: day, today: "2026-12-04") == "Today, Dec 4")
        #expect(en.dayLabel("2026-12-03", current: day, today: "2026-12-04") == "Yesterday, Dec 3")
        #expect(en.dayLabel("2026-12-01", current: day, today: "2026-12-04") == "Tue, Dec 1")
    }

    @Test func swedish() {
        let day = current("2026-12-04")
        #expect(sv.dayLabel("2026-12-04", current: day, today: "2026-12-04") == "Idag, 4 dec.")
        #expect(sv.dayLabel("2026-12-03", current: day, today: "2026-12-04") == "Igår, 3 dec.")
        #expect(sv.dayLabel("2026-12-01", current: day, today: "2026-12-04") == "tis 1 dec.")
    }

    /// SWF-173 AC9: back from Tonight in the evening is today, after midnight yesterday.
    @Test func tonightAndTheDayBeforeIt() {
        let night = current("2026-11-21", tonight: true)
        #expect(en.dayLabel("2026-11-21", current: night, today: "2026-11-20") == "Tonight")
        #expect(sv.dayLabel("2026-11-21", current: night, today: "2026-11-21") == "I natt")
        #expect(en.dayLabel("2026-11-20", current: night, today: "2026-11-20") == "Today, Nov 20")
        #expect(en.dayLabel("2026-11-19", current: night, today: "2026-11-20") == "Yesterday, Nov 19")
        #expect(en.dayLabel("2026-11-20", current: night, today: "2026-11-21") == "Yesterday, Nov 20")
        // Past midnight with nobody in bed yet, the day hasn't changed.
        #expect(en.dayLabel("2026-11-20", current: current("2026-11-20"), today: "2026-11-21") == "Today, Nov 20")
        #expect(en.dayLabel("2026-11-19", current: current("2026-11-20"), today: "2026-11-21") == "Yesterday, Nov 19")
    }

    // A label for a date must never drift to a neighbouring day in the device's zone.
    @Test func keepsTheCalendarDateAcrossZones() {
        #expect(en.dayLabel("2026-03-29", current: current("2026-04-01"), today: "2026-04-01") == "Sun, Mar 29")
        #expect(en.dayLabel("2026-10-25", current: current("2026-10-26"), today: "2026-10-26") == "Yesterday, Oct 25")
    }
}

@Suite struct TileStatusTests {
    private let now = d("2026-07-30T14:00:00Z")

    @Test func feedTile() {
        let running = ActiveBreastfeed(
            currentSide: .left, currentSideStartedAt: d("2026-07-30T13:48:00Z"), isPaused: false)
        let paused = ActiveBreastfeed(currentSide: .right, currentSideStartedAt: nil, isPaused: true)
        let bottle = LastFeed(detail: .bottle(amountMl: 90), at: d("2026-07-30T13:05:00Z"))
        #expect(en.feedTile(active: running, lastFeed: nil, now: now) == TileStatus(value: "Left", meta: "12 min"))
        #expect(en.feedTile(active: paused, lastFeed: nil, now: now) == TileStatus(value: "Right", meta: "Paused"))
        #expect(en.feedTile(active: nil, lastFeed: bottle, now: now) == TileStatus(value: "Bottle", meta: "55 min ago"))
        #expect(en.feedTile(active: nil, lastFeed: nil, now: now) == TileStatus(value: "Not yet"))
        #expect(sv.feedTile(active: paused, lastFeed: nil, now: now) == TileStatus(value: "Höger", meta: "Pausad"))
    }

    @Test func diaperTile() {
        let last = DiaperSummary(diaperType: .pee, size: .small, at: d("2026-07-30T13:05:00Z"))
        #expect(en.diaperTile(last, now: now) == TileStatus(value: "Pee, small", meta: "55 min ago"))
        #expect(en.diaperTile(nil, now: now) == TileStatus(value: "Not yet"))
    }

    @Test func vitaminDTile() {
        let dose = VitaminDSummary(eventId: "v1", at: d("2026-07-30T06:30:00Z"), loggedByName: "Ada")
        #expect(en.vitaminDTile(dose) == TileStatus(value: "Ada", meta: "08:30"))
        #expect(
            en.vitaminDTile(VitaminDSummary(eventId: "v1", at: d("2026-07-30T06:30:00Z"), loggedByName: nil))
                == TileStatus(value: "08:30"))
        #expect(en.vitaminDTile(nil) == TileStatus(value: "Not given"))
        #expect(sv.vitaminDTile(nil) == TileStatus(value: "Ej given"))
    }
}

@Suite struct HeroFormatTests {
    private let now = d("2026-07-30T14:00:00Z")

    @Test func runningSleep() {
        #expect(en.sleepingTitle("Elsa") == "Elsa is sleeping")
        #expect(en.sleepingSubtitle(d("2026-07-30T12:36:00Z"), now: now) == "Started 1h 24m ago")
        #expect(sv.sleepingTitle("Elsa") == "Elsa sover")
        #expect(sv.sleepingSubtitle(d("2026-07-30T12:36:00Z"), now: now) == "Startade för 1 h 24 min sedan")
    }

    @Test func runningBreastfeed() {
        let running = ActiveBreastfeed(
            currentSide: .left, currentSideStartedAt: d("2026-07-30T13:48:00Z"), isPaused: false)
        let paused = ActiveBreastfeed(currentSide: .left, currentSideStartedAt: nil, isPaused: true)
        #expect(en.feedingTitle("Elsa") == "Elsa is feeding")
        #expect(en.feedingSubtitle(running, now: now) == "Left · 12 min")
        #expect(sv.feedingSubtitle(paused, now: now) == "Vänster · Pausad")
    }
}

@Suite struct SavedConfirmationFormatTests {
    @Test func sleep() {
        let start = d("2026-07-30T21:40:00Z")
        let end = d("2026-07-30T23:05:00Z")
        // Crosses Stockholm midnight: clock times only.
        #expect(en.savedSleep(minutes: 85, startedAt: start, endedAt: end) == "1h 25m · 23:40–01:05")
        #expect(sv.savedSleep(minutes: 85, startedAt: start, endedAt: end) == "1 h 25 min · 23:40–01:05")
    }

    private var now: Date { d("2026-07-30T10:00:00Z") }  // 12:00 Stockholm

    @Test func bottle() {
        #expect(en.savedBottle(90, now: now) == "90 ml · just now")
        #expect(sv.savedBottle(135, now: now) == "135 ml · nyss")
        // D2: a picked time instead of "just now", with its day when that isn't today.
        #expect(en.savedBottle(120, at: d("2026-07-30T09:00:00Z"), now: now) == "120 ml · 11:00")
        #expect(sv.savedBottle(120, at: d("2026-07-29T21:50:00Z"), now: now) == "120 ml · Igår, 23:50")
    }

    @Test func diaper() {
        let largePoop = DiaperOption(type: .poop, size: .large)
        #expect(en.savedDiaper(largePoop, now: now) == "Poop, large · just now")
        #expect(en.savedDiaper(DiaperOption(type: .empty, size: nil), now: now) == "Dry · just now")
        #expect(sv.savedDiaper(DiaperOption(type: .empty, size: nil), now: now) == "Torr · nyss")
        #expect(sv.savedDiaper(largePoop, at: d("2026-07-30T09:00:00Z"), now: now) == "Bajs, stor · 11:00")
    }

    /// AC1: the log sheets' Time row.
    @Test func logTimeReadsNowUntilATimeIsPicked() {
        #expect(en.logTime(nil, now: now) == "Now, 12:00")
        #expect(sv.logTime(nil, now: now) == "Nu, 12:00")
        #expect(en.logTime(d("2026-07-30T09:00:00Z"), now: now) == "11:00")
        #expect(en.logTime(d("2026-07-29T21:50:00Z"), now: now) == "Yesterday, 23:50")
        #expect(en.logTime(d("2026-07-28T09:00:00Z"), now: now) == "Tue, Jul 28, 11:00")
    }

    @Test func vitaminDPending() {
        #expect(en.vitaminDTile(nil, pending: true) == TileStatus(value: "Logging…"))
        #expect(sv.vitaminDTile(nil, pending: true) == TileStatus(value: "Loggar…"))
    }
}

// The running-breastfeed screen (PWA `formatTimer`, `log.breastfeed.*`).
@Suite struct BreastfeedFormatTests {
    @Test(arguments: [(0.0, "00:00"), (5.4, "00:05"), (65, "01:05"), (599.6, "10:00"), (3725, "62:05"), (-3, "00:00")])
    func timerIsZeroPaddedMinutesAndSeconds(seconds: TimeInterval, expected: String) {
        #expect(en.timer(seconds) == expected)
    }

    @Test func totalHeader() {
        #expect(en.breastfeedTotal(minutes: 0) == "Total 0 min")
        #expect(en.breastfeedTotal(minutes: 84) == "Total 1h 24m")
        #expect(sv.breastfeedTotal(minutes: 12) == "Totalt 12 min")
    }

    @Test func switchToTheOtherSide() {
        #expect(en.switchTo(.right) == "Switch to Right")
        // Swedish lowercases the side mid-sentence, as the PWA does.
        #expect(sv.switchTo(.left) == "Byt till vänster")
    }

    // SWF-62: the side tiles' VoiceOver labels, moved down from TrackingUITests.
    @Test func sideTileLabels() {
        #expect(en.sideTileLabel(.left, minutes: 0, paused: false, current: true) == "Left, 0 min, Feeding")
        #expect(en.sideTileLabel(.right, minutes: 3, paused: false, current: false) == "Right, 3 min, Switch to Right")
        #expect(en.sideTileLabel(.right, minutes: 0, paused: true, current: true) == "Right, 0 min, Paused")
        #expect(en.sideTileLabel(.left, minutes: 4, paused: true, current: false) == "Left, 4 min, Tap to resume")
        #expect(sv.sideTileLabel(.left, minutes: 0, paused: false, current: true) == "Vänster, 0 min, Ammar")
    }

    @Test func startButtons() {
        #expect(en.startSide(.left) == "Start Left")
        #expect(sv.startSide(.right) == "Starta höger")
    }

    @Test func savedLineMatchesTheTimelineRow() {
        #expect(en.savedBreastfeed(durationMinutes: 18, leftMinutes: 8, rightMinutes: 10) == "18 min · R10/L8")
        #expect(
            en.savedBreastfeed(durationMinutes: 18, leftMinutes: 8, rightMinutes: 10)
                == en.eventDescription(.breastfeed(durationMinutes: 18, leftMinutes: 8, rightMinutes: 10)))
        #expect(sv.savedBreastfeed(durationMinutes: 2, leftMinutes: 1, rightMinutes: 1) == "2 min · V1/H1")
    }
}

// Edit breastfeeding's copy (SWF-172): "side", never "segment".
@Suite struct SegmentCopyTests {
    @Test func errorsInBothLanguages() {
        let cases: [(SegmentValidationError, String, String)] = [
            (
                .init(rule: .empty), "A session needs at least one side. Delete the event instead.",
                "En omgång behöver minst en sida. Radera händelsen istället."
            ),
            (.init(rule: .overMax), "A session can have at most 20 sides.", "En omgång kan ha högst 20 sidor."),
            (
                .init(rule: .incomplete, index: 2), "Side 3 needs both a start and an end.",
                "Sida 3 behöver både en start och ett slut."
            ),
            (
                .init(rule: .endsBeforeStart, index: 0), "Side 1 ends before it starts.",
                "Sida 1 slutar innan den börjar."
            ),
            (
                .init(rule: .overlapping, index: 1), "Side 2 starts before the previous one ends.",
                "Sida 2 börjar innan den föregående slutar."
            ),
        ]
        for (error, english, swedish) in cases {
            #expect(en.segmentError(error) == english)
            #expect(sv.segmentError(error) == swedish)
        }
    }

    /// AC5: the day, start–end and length on top, with left then right beside it.
    @Test func summaryShowsDayWindowTotalAndSides() {
        let summary = SegmentSummary(
            totalMinutes: 25, leftMinutes: 10, rightMinutes: 15, startedAt: d("2026-07-30T12:05:00Z"),
            endedAt: d("2026-07-30T12:35:00Z"))
        let today = d("2026-07-30T18:00:00Z")
        #expect(en.feedWindow(summary, now: today) == "Today, 14:05–14:35")
        #expect(sv.feedWindow(summary, now: today) == "Idag, 14:05–14:35")
        #expect(en.feedWindow(summary, now: today + 24 * 60 * minute) == "Yesterday, 14:05–14:35")
        #expect(en.feedWindow(summary, now: today + 72 * 60 * minute) == "Thu, Jul 30, 14:05–14:35")
        #expect(en.breastfeedLength(summary) == "25 min")
        #expect(en.sideTotals(summary) == "L10/R15" && sv.sideTotals(summary) == "V10/H15")
        #expect(en.feedWindow(SegmentSummary(), now: today) == nil)
        #expect(en.breastfeedLength(SegmentSummary()) == "—")
    }

    @Test func sideRowShowsItsTimesAndLength() {
        let start = d("2026-07-30T10:29:00Z")
        #expect(
            en.sideTimes(EditableSegment(side: .left, startedAt: start, endedAt: start + 10 * minute))
                == TileStatus(value: "12:29–12:39", meta: "10 min"))
        #expect(en.sideTimes(EditableSegment(side: .left, startedAt: start)) == TileStatus(value: "12:29 –"))
        #expect(en.sideTimes(EditableSegment(side: .left)) == TileStatus(value: "—"))
        #expect(
            en.sideTimes(EditableSegment(side: .left, startedAt: start, endedAt: start - minute)).meta == nil)
    }
}

@Suite struct SettingsFormatTests {
    @Test func bornLineInBothLanguages() {
        // 2026-12-06 12:00 Stockholm: 5 months and 5 days after Jul 1.
        let now = d("2026-12-06T11:00:00Z")
        #expect(en.born(birthDate: "2026-07-01", now: now) == "Born Jul 1, 2026 · 5mo")
        #expect(sv.born(birthDate: "2026-07-01", now: now) == "Född 1 juli 2026 · 5 mån")
    }

    // 23:30 UTC on Jul 28 is already Jul 29 in Stockholm (and Jul 29 in Auckland would be wrong too).
    @Test func joinedUsesTheStockholmDay() {
        #expect(en.joined(d("2026-07-28T23:30:00Z")) == "Joined Jul 29, 2026")
        #expect(sv.joined(d("2026-07-28T23:30:00Z")) == "Gick med 29 juli 2026")
    }
}

// Settings › Household's iCloud row (SWF-62: moved down from SettingsAndDevelopmentUITests).
@Suite struct SyncStatusDetailTests {
    @Test func syncOffOnThisIPhone() {
        #expect(en.syncStatusDetail(nil) == "Off on this iPhone")
        #expect(sv.syncStatusDetail(nil) == "Av på den här iPhonen")
    }

    @Test func noICloudAccountAsksToSignIn() {
        #expect(en.syncStatusDetail(.noAccount) == "Sign in to iCloud to sync & share")
        #expect(sv.syncStatusDetail(.noAccount) == "Logga in på iCloud för att synka och dela")
    }

    @Test func otherStates() {
        #expect(en.syncStatusDetail(.starting) == "Checking iCloud…")
        #expect(en.syncStatusDetail(.available) == "On. Changes reach every caregiver within seconds.")
        #expect(en.syncStatusDetail(.quotaExceeded) == "iCloud storage is full. Everything is saved on this iPhone.")
    }
}
