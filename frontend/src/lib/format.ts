import { getLocaleTag, t } from '$lib/i18n/state.svelte';
import type { DiaperType, EventDetail, FeedDetail, TimelineEvent } from '$lib/types';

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
		hour12: false
	});
}

export function toDatetimeLocalValue(iso: string): string {
	const date = new Date(iso);
	const year = date.getFullYear();
	const month = String(date.getMonth() + 1).padStart(2, '0');
	const day = String(date.getDate()).padStart(2, '0');
	const hours = String(date.getHours()).padStart(2, '0');
	const minutes = String(date.getMinutes()).padStart(2, '0');
	return `${year}-${month}-${day}T${hours}:${minutes}`;
}

export function fromDatetimeLocalValue(value: string): string {
	const date = new Date(value);
	return date.toISOString();
}

export function greeting(now: Date): string {
	const hour = now.getHours();
	if (hour < 12) return t().today.greeting.morning;
	if (hour < 18) return t().today.greeting.afternoon;
	return t().today.greeting.evening;
}

export function formatDiaperType(type: DiaperType): string {
	return t().today.diaperType[type];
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

export function formatFeedSummary(detail: FeedDetail): string {
	if (detail.kind === 'bottle') return t().today.stats.bottleSummary(detail.amountMl);
	return t().today.stats.breastSummary(
		...sortedBreastSides(detail.leftMinutes, detail.rightMinutes)
	);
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
	// no timezone of its own, and `now` is a real instant whose local calendar date is what the
	// viewer perceives as "today". Mapping both to UTC-midnight-of-their-calendar-day and diffing
	// avoids the up-to-1-day drift that parsing `birthDate` as UTC-midnight but diffing against a
	// local-time `now.getTime()` would introduce for viewers away from UTC.
	const [birthYearStr, birthMonthStr, birthDayStr] = birthDate.split('-');
	const birthUtcMidnight = Date.UTC(
		Number(birthYearStr),
		Number(birthMonthStr) - 1,
		Number(birthDayStr)
	);
	const nowLocalMidnightAsUtc = Date.UTC(now.getFullYear(), now.getMonth(), now.getDate());
	const totalDays = Math.max(
		0,
		Math.floor((nowLocalMidnightAsUtc - birthUtcMidnight) / 86_400_000)
	);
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
			return formatDiaperType(detail.diaperType);
	}
}

/** The timeline's time column: `14:00–14:30` for a finished sleep/breastfeed, `14:00 –` for one
 *  still running, and a bare `14:00` for the instant kinds.
 *
 *  The shape is chosen by `detail.kind`, never by whether `endedAt` is set: the backend stores
 *  `EndTime == StartTime` on bottle and diaper events, so keying off the timestamp would render
 *  those as a zero-length range (`12:05–12:05`). */
export function formatEventTime(event: TimelineEvent): string {
	const startedAt = formatClockTime(event.at);
	if (event.detail.kind === 'bottle' || event.detail.kind === 'diaper') return startedAt;
	if (!event.endedAt) return t().today.timeline.timeRangeOngoing(startedAt);

	const range = t().today.timeline.timeRange(startedAt, formatClockTime(event.endedAt));
	const days = localDaysSpanned(event.at, event.endedAt);
	return days > 0 ? t().today.timeline.timeRangeNextDay(range, days) : range;
}

/** How many local calendar days a range crosses — 1 for a 22:00→06:00 night sleep, 0 for one that
 *  starts and ends the same day.
 *
 *  The comparison has to be local, not UTC: both ends are printed by `formatClockTime`, which
 *  renders in the viewer's timezone, so a rollover the viewer can see is a local-midnight
 *  crossing. Comparing UTC dates instead would mark the wrong rows for anyone away from UTC.
 *  Returns 0 for a range that ends before it starts, so malformed data gets no marker. */
function localDaysSpanned(startIso: string, endIso: string): number {
	const start = new Date(startIso);
	const end = new Date(endIso);
	const startMidnight = new Date(start.getFullYear(), start.getMonth(), start.getDate()).getTime();
	const endMidnight = new Date(end.getFullYear(), end.getMonth(), end.getDate()).getTime();
	return Math.max(0, Math.round((endMidnight - startMidnight) / 86_400_000));
}
