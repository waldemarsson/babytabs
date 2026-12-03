import { APP_TIME_ZONE, appDateString } from '#lib/app-timezone.js';
import type { DiaperCounts } from '#lib/events.js';
import { getLocaleTag, t } from '#lib/i18n/state.svelte.js';
import type { DailyTotals } from '#lib/today-view-model.js';
import type { DiaperSize, DiaperType, EventDetail, FeedDetail, TimelineEvent } from '#lib/types.js';

/** Formats a millisecond duration as "1h 24m" / "55 min" / "3h", matching the design's time labels. */
export function formatDuration(ms: number): string {
	const totalMinutes = Math.max(0, Math.round(ms / 60_000));
	const hours = Math.floor(totalMinutes / 60);
	const minutes = totalMinutes % 60;

	if (hours === 0) return t().duration.minutes(minutes);
	if (minutes === 0) return t().duration.hours(hours);
	return t().duration.hoursAndMinutes(hours, minutes);
}

export function formatElapsedSince(iso: string, now: Date): string {
	return formatDuration(now.getTime() - new Date(iso).getTime());
}

export function formatRelativeTime(iso: string, now: Date): string {
	return t().duration.ago(formatDuration(now.getTime() - new Date(iso).getTime()));
}

export function formatClockTime(iso: string): string {
	return new Date(iso).toLocaleTimeString(getLocaleTag(), {
		hour: '2-digit',
		minute: '2-digit',
		hour12: false,
		timeZone: APP_TIME_ZONE
	});
}

/** Device-local by design, not an oversight: `datetime-local` inputs have no timezone, and the
 *  browser interprets whatever value is typed into one in the *device's* zone. Converting here
 *  would make the field disagree with itself. This is the one place the Sweden-only assumption is
 *  load-bearing — a caregiver editing an event time on a device set to another zone gets that
 *  device's zone. See `docs/architecture.md`. */
export function toDatetimeLocalValue(iso: string): string {
	const date = new Date(iso);
	const year = date.getFullYear();
	const month = String(date.getMonth() + 1).padStart(2, '0');
	const day = String(date.getDate()).padStart(2, '0');
	const hours = String(date.getHours()).padStart(2, '0');
	const minutes = String(date.getMinutes()).padStart(2, '0');
	return `${year}-${month}-${day}T${hours}:${minutes}`;
}

/** The inverse of `toDatetimeLocalValue`, and device-local for the same reason. */
export function fromDatetimeLocalValue(value: string): string {
	const date = new Date(value);
	return date.toISOString();
}

/** Device-local by design: the greeting reflects where the reader is standing, not which calendar
 *  day the app is resolving. Deliberately unpinned, unlike `formatClockTime`. */
export function greeting(now: Date): string {
	const hour = now.getHours();
	if (hour < 12) return t().today.greeting.morning;
	if (hour < 18) return t().today.greeting.afternoon;
	return t().today.greeting.evening;
}

export function formatDiaperType(type: DiaperType, size: DiaperSize | null): string {
	if (type === 'empty') return t().today.diaperType.empty;
	return t().today.diaperType.sized(
		t().today.diaperSize[size ?? 'small'],
		t().today.diaperType[type]
	);
}

/** Formats an elapsed duration as "MM:SS" for a live-ticking timer (the current-side card on the
 *  active breastfeed screen) — digits and a colon only, so no locale key is needed. */
export function formatTimer(ms: number): string {
	const totalSeconds = Math.max(0, Math.round(ms / 1000));
	const minutes = Math.floor(totalSeconds / 60);
	const seconds = totalSeconds % 60;
	return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`;
}

/** Orders a breastfeed's two sides by descending minutes (matches both the design's "L10/R8" and
 *  "R9/L8" examples — the side with more time always comes first). */
export function sortedBreastSides(
	leftMinutes: number,
	rightMinutes: number
): [firstLabel: string, firstMinutes: number, secondLabel: string, secondMinutes: number] {
	const breast = t().today.breast;
	return leftMinutes >= rightMinutes
		? [breast.leftAbbr, leftMinutes, breast.rightAbbr, rightMinutes]
		: [breast.rightAbbr, rightMinutes, breast.leftAbbr, leftMinutes];
}

/** The Feed tile's value for a *finished* feed. Names no method — the tile's icon is chosen from
 *  the same feed and already carries that — so this is the substance only, the way
 *  `formatEventDescription` treats a timeline row. A running breastfeed doesn't come through here:
 *  the tile shows its live side instead. */
export function formatFeedSummary(detail: FeedDetail): string {
	if (detail.kind === 'bottle') return t().today.stats.bottleSummary;
	return t().today.stats.breastSummary(
		...sortedBreastSides(detail.leftMinutes, detail.rightMinutes)
	);
}

/** The summary card's sleep total: today's minutes as "6h 42m", or the empty marker at zero — which
 *  now only a nap logged at zero minutes can reach, since the card drops the sleep row outright on a
 *  day with no sleep at all. */
export function formatSleepTotal(minutes: number): string {
	if (minutes <= 0) return t().today.dailySummary.none;
	return formatDuration(minutes * 60_000);
}

/** A y-axis gridline label for an hour-stepped duration chart (the Charts sleep tab): whole hours
 *  read "0h", "4h", "8h" — the origin included, so the axis reads in one unit — and the half-hour
 *  steps a range of only short naps gets fall back to `formatDuration` ("30 min", "1h 30m"). */
export function formatHourAxisLabel(minutes: number): string {
	if (minutes % 60 === 0) return t().duration.hours(minutes / 60);
	return formatDuration(minutes * 60_000);
}

/** The summary card's feed total: `1h 05m · 180 ml` on a mixed day, and just the half the day had
 *  otherwise. The two are still never added — a minute at the breast and a millilitre of formula
 *  aren't the same thing — they only share a line, which the row layout has room for where the old
 *  column layout didn't. Breast minutes lead: time fed is the number a caregiver reaches for first.
 *
 *  The empty marker is reachable only by a feed logged at zero of both units, since the card drops
 *  the feed row entirely on a day with no feeds at all. */
export function formatFeedTotal(totals: DailyTotals): string {
	const summary = t().today.dailySummary;
	const breast =
		totals.breastfeedMinutes > 0 ? formatDuration(totals.breastfeedMinutes * 60_000) : '';
	const bottle = totals.bottleMl > 0 ? summary.milliliters(totals.bottleMl) : '';

	if (breast && bottle) return summary.feedTotal(breast, bottle);
	return breast || bottle || summary.none;
}

/** The summary card's diaper sub-line: "5 pee · 3 poop", with "empty" appended only when there
 *  were any — unlike the card this replaces, which spent width on "0 nothing" most days. */
export function formatDiaperBreakdown(counts: DiaperCounts): string {
	const summary = t().today.dailySummary;
	return counts.empty > 0
		? summary.diaperBreakdownWithEmpty(counts.pee, counts.poop, counts.empty)
		: summary.diaperBreakdown(counts.pee, counts.poop);
}

/** Formats a `YYYY-MM-DD` birth date as a locale-aware "Jun 14, 2026"-style string, for the
 *  Babies list / Edit baby screens. */
export function formatBirthDate(birthDate: string): string {
	return new Date(`${birthDate}T00:00:00Z`).toLocaleDateString(getLocaleTag(), {
		month: 'short',
		day: 'numeric',
		year: 'numeric',
		timeZone: 'UTC'
	});
}

/** Whole calendar months between two UTC-midnight calendar days — 0 until the day-of-month comes
 *  round again, so a baby born on the 30th turns "1mo" on the 30th and not three days early. */
function wholeMonthsBetween(birth: Date, today: Date): number {
	const months =
		(today.getUTCFullYear() - birth.getUTCFullYear()) * 12 +
		(today.getUTCMonth() - birth.getUTCMonth());
	return today.getUTCDate() < birth.getUTCDate() ? months - 1 : months;
}

/** Formats the elapsed age since a `YYYY-MM-DD` birth date, coarsening as the baby grows — the
 *  unit pair a caregiver actually uses at each stage:
 *
 *  | elapsed        | shown     |
 *  | -------------- | --------- |
 *  | the day itself | `Newborn` |
 *  | 1–13 days      | `6d`      |
 *  | 2w – <3mo      | `9w 2d`   |
 *  | 3mo – <2y      | `5mo 2w`  |
 *  | 2y+            | `2y 4mo`  |
 *
 *  A zero remainder is dropped (`3mo`, never `3mo 0w`). Days stand alone for the first fortnight
 *  because "0w 5d" is noise, and years start at 24 months rather than 12 because the second year
 *  is spoken in months — "18 months", not "1y 6mo".
 *
 *  Rendered next to the baby's name on Today and in the Babies list's "Born {date} · {age}" copy.
 *  A future birth date clamps to `Newborn`. */
export function formatBabyAge(birthDate: string, now: Date): string {
	// Compare calendar dates rather than instants: `birthDate` is a plain Y-M-D calendar date with
	// no timezone of its own, and `now` is a real instant. "Today" is the Stockholm calendar date
	// of that instant (never the device's), so the instant is mapped to that calendar day first —
	// which avoids the up-to-1-day drift a mixed instant/date diff has.
	return formatBabyAgeOn(birthDate, appDateString(now)) ?? t().age.newborn;
}

/** The age `formatBabyAge` shows on the calendar day `onDate` (`YYYY-MM-DD`), for a date that isn't
 *  today — the weight list's age at each measurement. Both sides are plain calendar dates, mapped
 *  to UTC midnight of their own day and diffed. `null` for a date before the birth date: that is
 *  bad data (a birth date edited after the fact), not a newborn. */
export function formatBabyAgeOn(birthDate: string, onDate: string): string | null {
	const birth = new Date(`${birthDate}T00:00:00Z`);
	const today = new Date(`${onDate}T00:00:00Z`);
	const totalDays = Math.floor((today.getTime() - birth.getTime()) / 86_400_000);
	if (totalDays < 0) return null;
	if (totalDays === 0) return t().age.newborn;
	if (totalDays < 14) return t().age.days(totalDays);

	// Months are counted on the calendar, never as `totalDays / 30`: that divisor gains a day every
	// month, which surfaces as a baby turning "3mo" a week early and "12mo" five days early.
	const months = wholeMonthsBetween(birth, today);

	if (months < 3) {
		const weeks = Math.floor(totalDays / 7);
		const days = totalDays % 7;
		return days === 0 ? t().age.weeks(weeks) : t().age.weeksAndDays(weeks, days);
	}

	if (months < 24) {
		// The remainder is measured from the monthly anniversary, not from `totalDays % 30`, for the
		// same reason. `Date.UTC` rolls a day-of-month the target month doesn't have forward (Aug 31
		// + 6 months lands on Mar 3), which can put the anniversary one or two days *after* today —
		// hence the clamp, which reads as the plain month with no remainder.
		const anniversary = Date.UTC(
			birth.getUTCFullYear(),
			birth.getUTCMonth() + months,
			birth.getUTCDate()
		);
		const weeks = Math.max(0, Math.floor((today.getTime() - anniversary) / (7 * 86_400_000)));
		return weeks === 0 ? t().age.months(months) : t().age.monthsAndWeeks(months, weeks);
	}

	const years = Math.floor(months / 12);
	const remainingMonths = months % 12;
	return remainingMonths === 0
		? t().age.years(years)
		: t().age.yearsAndMonths(years, remainingMonths);
}

function formatSessionDuration(totalMinutes: number, dayMinutes: number | null): string {
	const total = formatDuration(totalMinutes * 60_000);
	if (dayMinutes == null) return total;
	return t().today.timeline.partialDuration(formatDuration(dayMinutes * 60_000), total);
}

/** The timeline's details column. No event name — the row's icon carries that — so this is the
 *  event's substance only: how long, how much, which sides, which kind of diaper.
 *
 *  `dayMinutes` is set for a session crossing midnight (see `partialDayMinutes`): the row then leads
 *  with that day's share — what the day's totals count — and keeps the full length in parentheses,
 *  `40 min (1h 10m)`. */
export function formatEventDescription(
	detail: EventDetail,
	dayMinutes: number | null = null
): string {
	switch (detail.kind) {
		case 'sleep':
			return formatSessionDuration(detail.durationMinutes, dayMinutes);
		case 'bottle':
			return t().today.timeline.bottle(detail.amountMl);
		case 'breastfeed':
			return t().today.timeline.breastfeed(
				formatSessionDuration(detail.durationMinutes, dayMinutes),
				...sortedBreastSides(detail.leftMinutes, detail.rightMinutes)
			);
		case 'diaper':
			return formatDiaperType(detail.diaperType, detail.size);
		case 'vitaminD':
			return t().today.timeline.vitaminD(detail.drops);
	}
}

/** A grouped sleep row's time column: the first member's start to the last member's end. */
export function formatSleepGroupTime(group: { at: string; endedAt: string | null }): string {
	const startedAt = formatClockTime(group.at);
	if (!group.endedAt) return t().today.timeline.timeRangeOngoing(startedAt);
	return t().today.timeline.timeRange(startedAt, formatClockTime(group.endedAt));
}

/** A grouped sleep row's details: real sleep time plus how many segments it spans. */
export function formatSleepGroupDescription(totalMinutes: number, count: number): string {
	return t().today.timeline.sleepGroup(formatDuration(totalMinutes * 60_000), count);
}

/** The timeline's time column: `14:00–14:30` for a finished sleep/breastfeed, `14:00 –` for one
 *  still running, and a bare `14:00` for the instant kinds. Always the event's full range, whichever
 *  day's section the row sits in.
 *
 *  A range that crosses midnight (`22:00–04:00`) gets no rollover marker here — nothing in this app
 *  spans more than one night, so the later time can only be the next morning. Such a session is
 *  listed under both days; under the later one `Timeline.svelte` renders a separate "prev. day"
 *  line beneath this range, so `22:00` doesn't read as tonight's.
 *
 *  The shape is chosen by `detail.kind`, never by whether `endedAt` is set: the backend stores
 *  `EndTime == StartTime` on bottle, diaper, and vitamin D events, so keying off the timestamp
 *  would render those as a zero-length range (`12:05–12:05`). */
export function formatEventTime(event: TimelineEvent): string {
	const startedAt = formatClockTime(event.at);
	if (
		event.detail.kind === 'bottle' ||
		event.detail.kind === 'diaper' ||
		event.detail.kind === 'vitaminD'
	) {
		return startedAt;
	}
	if (!event.endedAt) return t().today.timeline.timeRangeOngoing(startedAt);

	return t().today.timeline.timeRange(startedAt, formatClockTime(event.endedAt));
}
