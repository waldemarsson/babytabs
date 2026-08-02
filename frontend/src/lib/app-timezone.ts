/**
 * The single calendar timezone the app resolves days in. The household is two people in Sweden, so
 * "today" is the Stockholm calendar day for everyone — never the device's day, and never the UTC
 * day. The backend holds the matching constant in `BabyTabs.Domain.Common.AppTimeZone`.
 *
 * This covers *which day* a moment belongs to. Formatting an instant for display is a separate
 * concern handled in `format.ts`, and `datetime-local` inputs stay device-local by design.
 */
export const APP_TIME_ZONE = 'Europe/Stockholm';

const dateFormatter = new Intl.DateTimeFormat('sv-SE', {
	timeZone: APP_TIME_ZONE,
	year: 'numeric',
	month: '2-digit',
	day: '2-digit'
});

const hourFormatter = new Intl.DateTimeFormat('sv-SE', {
	timeZone: APP_TIME_ZONE,
	hour: 'numeric',
	// `hourCycle: 'h23'` rather than `hour12: false`: the latter's midnight spelling ("24" vs "0")
	// is locale-dependent, and this module's `Intl` calls stay locale-agnostic on purpose (the
	// locale here is a formatting choice paired with the zone, not the UI language — see
	// `appDateString` above). `h23` pins midnight to `0` regardless of locale.
	hourCycle: 'h23'
});

/**
 * The Stockholm calendar date `at` falls on, as `YYYY-MM-DD` — the spelling `/events?date=` expects.
 *
 * `sv-SE` writes numeric dates in ISO order natively, so the formatter's output needs no part
 * reassembly. The locale is a *formatting* choice, unrelated to the UI language — it pairs with the
 * zone above because Sweden is what both describe. Note `toISOString().slice(0, 10)` is not a
 * substitute: it yields the UTC date, which is a day behind Stockholm for the last one or two hours
 * of every UTC day. `app-timezone.test.ts` pins the exact output, so a Node built without full ICU
 * (where this would fall back to `en-US` and start emitting `07/16/2026`) fails the suite loudly.
 */
export function appDateString(at: Date): string {
	return dateFormatter.format(at);
}

/**
 * The Stockholm clock hour `at` falls in, 0–23. Midnight is `0`, never `24` (see the formatter's
 * `hourCycle` above).
 *
 * This is what the vitamin D warning compares the household's configured warning hour against
 * (`isVitaminDLate` in `today-view-model.ts`) — the device's own clock hour is never the right
 * input, since the harness pins the simulated device zone to `Pacific/Auckland`, 10–12 hours away
 * from Stockholm.
 */
export function appHour(at: Date): number {
	return Number(hourFormatter.format(at));
}

/**
 * The calendar day before a `YYYY-MM-DD` date, as `YYYY-MM-DD`.
 *
 * Arithmetic on the date parts, never subtraction of a duration: a Stockholm day holds 23, 24, or
 * 25 hours, so subtracting 24 hours lands on the wrong date on both DST transition days.
 *
 * Throws a `RangeError` naming the input if `date` is not a real `YYYY-MM-DD` calendar date.
 */
export function previousDateString(date: string): string {
	// Parsed and stepped in UTC purely to borrow Date's month/year/leap-day rollover, then read
	// back in UTC. No zone is involved in either direction, so this is not the `toISOString()`
	// current-date bug — there is no instant here whose day could be mis-resolved.
	const previous = new Date(`${date}T00:00:00Z`);

	// Both halves are load-bearing: the pattern rejects the wrong *shape* (`2026-7-1`), and the
	// Invalid Date check rejects the right shape with impossible parts (`2026-13-45`), which parses
	// to NaN and would otherwise reach `toISOString()` as a bare `RangeError: Invalid time value`
	// naming neither the input nor this function. An in-range but non-existent day (`2026-02-30`)
	// is *not* rejected — Date rolls it forward to Mar 2, which is fine for the callers here.
	if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(previous.getTime())) {
		throw new RangeError(`previousDateString expects a YYYY-MM-DD date, received "${date}".`);
	}

	previous.setUTCDate(previous.getUTCDate() - 1);
	return previous.toISOString().slice(0, 10);
}

/**
 * The Stockholm calendar date of `at`, split into numeric parts — for the segmented date pickers,
 * which bind a year/month/day each rather than one `YYYY-MM-DD` string.
 *
 * Month is 1-based, matching the `YYYY-MM-DD` spelling rather than `Date`'s 0-based month.
 */
export function appDateParts(at: Date): { year: number; month: number; day: number } {
	const [year, month, day] = appDateString(at).split('-');
	return { year: Number(year), month: Number(month), day: Number(day) };
}

/**
 * The Stockholm calendar dates the Today screen fetches, newest first: today and the day before it.
 *
 * Exactly two — the backend resolves the day boundary now (`AppTimeZone.DayRange`), so each date is
 * one `/events?date=` call whose response is one rendered section. The screen used to ask for three
 * UTC days and re-bucket them client-side; extracted here so that count and the dates themselves
 * stay assertable, since a route `+page.svelte` has no test harness.
 */
export function timelineDates(now: Date): [today: string, yesterday: string] {
	const today = appDateString(now);
	return [today, previousDateString(today)];
}
