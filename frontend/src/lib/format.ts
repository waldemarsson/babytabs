import { APP_TIME_ZONE, appDateString } from '$lib/app-timezone';
import type { DiaperCounts } from '$lib/events';
import { getLocaleTag, t } from '$lib/i18n/state.svelte';
import type { DailyTotals } from '$lib/today-view-model';
import type { DiaperSize, DiaperType, EventDetail, FeedDetail, TimelineEvent } from '$lib/types';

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

/** Formats the elapsed age since a `YYYY-MM-DD` birth date as "5mo"/"3w"/"2d"/"Newborn" — coarser
 *  than `formatDuration` (months/weeks/days, not hours/minutes), matching the Babies list card's
 *  "Born {date} · {age}" copy. */
export function formatBabyAge(birthDate: string, now: Date): string {
	// Compare calendar dates rather than instants: `birthDate` is a plain Y-M-D calendar date with
	// no timezone of its own, and `now` is a real instant. "Today" is the Stockholm calendar date
	// of that instant (never the device's), so both sides are mapped to UTC midnight of their own
	// calendar day and diffed — which avoids the up-to-1-day drift a mixed instant/date diff has.
	const birthUtcMidnight = Date.parse(`${birthDate}T00:00:00Z`);
	const todayUtcMidnight = Date.parse(`${appDateString(now)}T00:00:00Z`);
	const totalDays = Math.max(0, Math.floor((todayUtcMidnight - birthUtcMidnight) / 86_400_000));
	if (totalDays === 0) return t().settings.babies.ageNewborn;

	const months = Math.floor(totalDays / 30);
	if (months >= 1) return t().settings.babies.ageMonths(months);

	const weeks = Math.floor(totalDays / 7);
	if (weeks >= 1) return t().settings.babies.ageWeeks(weeks);

	return t().settings.babies.ageDays(totalDays);
}

/** The timeline's details column. No event name — the row's icon carries that — so this is the
 *  event's substance only: how long, how much, which sides, which kind of diaper. */
export function formatEventDescription(detail: EventDetail): string {
	switch (detail.kind) {
		case 'sleep':
			return formatDuration(detail.durationMinutes * 60_000);
		case 'bottle':
			return t().today.timeline.bottle(detail.amountMl);
		case 'breastfeed':
			return t().today.timeline.breastfeed(
				formatDuration(detail.durationMinutes * 60_000),
				...sortedBreastSides(detail.leftMinutes, detail.rightMinutes)
			);
		case 'diaper':
			return formatDiaperType(detail.diaperType, detail.size);
		case 'vitaminD':
			return t().today.timeline.vitaminD(detail.drops);
	}
}

/** The timeline's time column: `14:00–14:30` for a finished sleep/breastfeed, `14:00 –` for one
 *  still running, and a bare `14:00` for the instant kinds. A range that crosses midnight
 *  (`22:00–04:00`) gets no rollover marker — nothing in this app spans more than one night, so the
 *  later time can only be the next morning.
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
