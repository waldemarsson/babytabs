// The suite pins the simulated *device* zone to Pacific/Auckland (`TEST_DEVICE_ZONE` in
// vite.config.ts) — deliberately not the app's own Europe/Stockholm, so a helper that reads the
// device zone by mistake fails here instead of passing by coincidence. Two kinds of expectation
// live below and must not be conflated:
//
//   - Stockholm (UTC+2 in July, UTC+1 in January) for anything pinned to the app zone:
//     `formatClockTime`, `formatEventTime`, `formatBabyAge`.
//   - Auckland (UTC+12 in July) for the three deliberately device-local functions: `greeting` and
//     the `datetime-local` pair.
import { afterEach, describe, expect, it } from 'vitest';
import {
	formatBabyAge,
	formatBabyAgeOn,
	formatBirthDate,
	formatClockTime,
	formatDiaperBreakdown,
	formatDiaperType,
	formatDuration,
	formatElapsedSince,
	formatEventDescription,
	formatEventTime,
	formatFeedSummary,
	formatFeedTotal,
	formatHourAxisLabel,
	formatRelativeTime,
	formatSleepTotal,
	formatTimer,
	fromDatetimeLocalValue,
	greeting,
	sortedBreastSides,
	toDatetimeLocalValue
} from '#lib/format.js';
import { setLocale } from '#lib/i18n/state.svelte.js';
import type { DailyTotals } from '#lib/today-view-model.js';
import type { TimelineEvent } from '#lib/types.js';

const MINUTE = 60_000;

describe('formatDuration', () => {
	it.each([
		['zero', 0, '0 min'],
		['under an hour', 55 * MINUTE, '55 min'],
		['exactly an hour', 60 * MINUTE, '1h'],
		['exactly two hours', 120 * MINUTE, '2h'],
		['hours and minutes', 84 * MINUTE, '1h 24m'],
		['a single-digit minute remainder, zero-padded', 61 * MINUTE, '1h 01m']
	])('formats %s', (_label, ms, expected) => {
		expect(formatDuration(ms)).toBe(expected);
	});

	it('clamps a negative duration to zero rather than rendering "-5 min"', () => {
		expect(formatDuration(-5 * MINUTE)).toBe('0 min');
	});

	it('rounds to the nearest minute', () => {
		expect(formatDuration(90_000)).toBe('2 min');
	});
});

describe('formatElapsedSince / formatRelativeTime', () => {
	const now = new Date('2026-07-30T14:00:00Z');

	it('measures back from now', () => {
		expect(formatElapsedSince('2026-07-30T12:36:00Z', now)).toBe('1h 24m');
	});

	it('adds the "ago" suffix', () => {
		expect(formatRelativeTime('2026-07-30T13:05:00Z', now)).toBe('55 min ago');
	});
});

describe('clock and datetime-local values', () => {
	// Pinned to the app zone: the device is in Auckland, where all three of these instants read as
	// a different hour (and often a different day).
	it('renders a 24-hour Stockholm clock time in summer', () => {
		expect(formatClockTime('2026-07-30T12:05:00Z')).toBe('14:05');
	});

	it('renders a 24-hour Stockholm clock time in winter', () => {
		expect(formatClockTime('2026-01-15T12:05:00Z')).toBe('13:05');
	});

	it('renders both sides of the spring-forward transition', () => {
		expect(formatClockTime('2026-03-29T00:59:00Z')).toBe('01:59');
		expect(formatClockTime('2026-03-29T01:00:00Z')).toBe('03:00');
	});

	it('renders midnight as 00:xx, not 24:xx', () => {
		// 22:05Z is 00:05 in Stockholm. `hour12: false` has a long history of resolving to the h24
		// cycle for some locales, which renders midnight as "24:05" — pinned because the timeline's
		// small-hours rows are exactly where that would show.
		expect(formatClockTime('2026-07-30T22:05:00Z')).toBe('00:05');
		expect(formatClockTime('2026-01-15T23:00:00Z')).toBe('00:00');
	});

	it('renders both passes through the repeated fall-back hour', () => {
		expect(formatClockTime('2026-10-25T00:30:00Z')).toBe('02:30');
		expect(formatClockTime('2026-10-25T01:30:00Z')).toBe('02:30');
	});

	// Device-local by design (see format.ts) — so on an Auckland device these read as UTC+12,
	// and that is the assertion, not a bug to "fix" by pinning them.
	it('converts an instant to a device-local datetime-local input value', () => {
		expect(toDatetimeLocalValue('2026-07-30T12:05:00Z')).toBe('2026-07-31T00:05');
	});

	it('round-trips a datetime-local input value back to an instant', () => {
		expect(fromDatetimeLocalValue('2026-07-31T00:05')).toBe('2026-07-30T12:05:00.000Z');
	});
});

describe('greeting', () => {
	it.each([
		['early morning', new Date(2026, 6, 30, 6, 0), 'Good morning'],
		['just before noon', new Date(2026, 6, 30, 11, 59), 'Good morning'],
		['noon exactly', new Date(2026, 6, 30, 12, 0), 'Good afternoon'],
		['just before six', new Date(2026, 6, 30, 17, 59), 'Good afternoon'],
		['six exactly', new Date(2026, 6, 30, 18, 0), 'Good evening']
	])('greets at %s', (_label, now, expected) => {
		expect(greeting(now)).toBe(expected);
	});
});

describe('formatTimer', () => {
	it.each([
		['zero', 0, '00:00'],
		['seconds only', 5_000, '00:05'],
		['minutes and seconds', 65_000, '01:05'],
		['past an hour, without rolling over to hours', 3_600_000, '60:00']
	])('formats %s', (_label, ms, expected) => {
		expect(formatTimer(ms)).toBe(expected);
	});

	it('clamps a negative duration to zero', () => {
		expect(formatTimer(-1_000)).toBe('00:00');
	});
});

describe('sortedBreastSides', () => {
	it('puts the longer side first when it is the left', () => {
		expect(sortedBreastSides(10, 8)).toEqual(['L', 10, 'R', 8]);
	});

	it('puts the longer side first when it is the right', () => {
		expect(sortedBreastSides(8, 10)).toEqual(['R', 10, 'L', 8]);
	});

	it('breaks a tie in favor of the left', () => {
		expect(sortedBreastSides(9, 9)).toEqual(['L', 9, 'R', 9]);
	});
});

describe('formatFeedSummary', () => {
	// The Feed tile's icon names the method, so the text stays short enough to fit a third of the
	// tile row — the amount and the "Breast · " prefix both used to overflow it.
	it('leaves the method to the icon and reports only the substance', () => {
		expect(formatFeedSummary({ kind: 'bottle', amountMl: 90 })).toBe('Bottle');
		expect(
			formatFeedSummary({
				kind: 'breastfeed',
				durationMinutes: 18,
				leftMinutes: 10,
				rightMinutes: 8
			})
		).toBe('L10/R8');
	});
});

describe('formatDiaperType', () => {
	it.each([
		['pee', 'small', 'Small Pee'],
		['pee', 'large', 'Large Pee'],
		['poop', 'small', 'Small Poop'],
		['poop', 'large', 'Large Poop'],
		['both', 'small', 'Small Both'],
		['both', 'large', 'Large Both'],
		['empty', null, 'Empty']
	] as const)('maps %s %s to its label', (type, size, expected) => {
		expect(formatDiaperType(type, size)).toBe(expected);
	});
});

describe('formatBirthDate', () => {
	it('renders a calendar date without letting the local zone shift it', () => {
		expect(formatBirthDate('2026-06-14')).toBe('Jun 14, 2026');
	});
});

describe('formatBabyAge', () => {
	// Born 2026-07-30. Each case is a rung of the coarsening ladder or the boundary just below it.
	it.each([
		['the birth date itself', new Date(2026, 6, 30, 12, 0), 'Newborn'],
		['one day', new Date(2026, 6, 31, 12, 0), '1d'],
		// Days stand alone through the first fortnight rather than reading "1w 6d".
		['thirteen days', new Date(2026, 7, 12, 12, 0), '13d'],
		['fourteen days', new Date(2026, 7, 13, 12, 0), '2w'],
		['sixteen days', new Date(2026, 7, 15, 12, 0), '2w 2d'],
		// The day before three months is still weeks, and lands on an exact one.
		['the day before three months', new Date(2026, 9, 29, 12, 0), '13w'],
		['three months', new Date(2026, 9, 30, 12, 0), '3mo'],
		['four and a half months', new Date(2026, 11, 14, 12, 0), '4mo 2w'],
		// The second year is spoken in months all the way to the second birthday.
		['the day before two years', new Date(2028, 6, 29, 12, 0), '23mo 4w'],
		['two years', new Date(2028, 6, 30, 12, 0), '2y'],
		['two years and four months', new Date(2028, 10, 30, 12, 0), '2y 4mo']
	])('reports %s', (_label, now, expected) => {
		expect(formatBabyAge('2026-07-30', now)).toBe(expected);
	});

	// What `totalDays / 30` got wrong: it gained a day a month, reaching "12mo" five days before the
	// first birthday.
	it('counts months on the calendar rather than in 30-day blocks', () => {
		expect(formatBabyAge('2026-07-30', new Date(2027, 6, 25, 12, 0))).toBe('11mo 3w');
		expect(formatBabyAge('2026-07-30', new Date(2027, 6, 30, 12, 0))).toBe('12mo');
	});

	// Aug 31 + 6 months has no Feb 31 to land on, so the anniversary rolls forward past `now`.
	it('survives a monthly anniversary the target month is too short to hold', () => {
		expect(formatBabyAge('2026-08-31', new Date(2027, 2, 1, 12, 0))).toBe('6mo');
	});

	it('never reports a negative age for a future birth date', () => {
		expect(formatBabyAge('2026-08-30', new Date(2026, 6, 30, 12, 0))).toBe('Newborn');
	});

	// The reconciliation this function exists for, in both directions it can be got wrong.
	it("uses the Stockholm calendar day of `now`, not the device zone's", () => {
		// 15:00 in Stockholm on the 30th, but already 01:00 on the 31st on an Auckland device: the
		// baby is still a newborn.
		expect(formatBabyAge('2026-07-30', new Date('2026-07-30T13:00:00Z'))).toBe('Newborn');
	});

	it('uses the Stockholm calendar day of `now`, not its UTC day', () => {
		// 00:30 in Stockholm on the 31st while UTC is still on the 30th: the baby has turned a day.
		expect(formatBabyAge('2026-07-30', new Date('2026-07-30T22:30:00Z'))).toBe('1d');
	});
});

describe('formatBabyAgeOn', () => {
	// Born 2026-07-30: the same ladder as `formatBabyAge`'s table above, keyed by calendar date. Both
	// tables passing is what keeps the weight list's ages identical to Today's.
	it.each([
		['the birth date itself', '2026-07-30', 'Newborn'],
		['one day', '2026-07-31', '1d'],
		['thirteen days', '2026-08-12', '13d'],
		['fourteen days', '2026-08-13', '2w'],
		['sixteen days', '2026-08-15', '2w 2d'],
		['the day before three months', '2026-10-29', '13w'],
		['three months', '2026-10-30', '3mo'],
		['four and a half months', '2026-12-14', '4mo 2w'],
		['eleven months and three weeks', '2027-07-25', '11mo 3w'],
		['twelve months', '2027-07-30', '12mo'],
		['the day before two years', '2028-07-29', '23mo 4w'],
		['two years', '2028-07-30', '2y'],
		['two years and four months', '2028-11-30', '2y 4mo']
	])('reports %s', (_label, onDate, expected) => {
		expect(formatBabyAgeOn('2026-07-30', onDate)).toBe(expected);
	});

	it('survives a monthly anniversary the target month is too short to hold', () => {
		expect(formatBabyAgeOn('2026-08-31', '2027-03-01')).toBe('6mo');
	});

	// A date before the birth date is bad data (a birth date edited after the fact), not a newborn.
	it('reports no age for a date before the birth date', () => {
		expect(formatBabyAgeOn('2026-07-30', '2026-07-29')).toBeNull();
	});
});

describe('formatEventDescription', () => {
	it.each([
		['sleep', { kind: 'sleep', durationMinutes: 90 } as const, '1h 30m'],
		['a bottle', { kind: 'bottle', amountMl: 90 } as const, '90 ml'],
		[
			'a breastfeed',
			{ kind: 'breastfeed', durationMinutes: 18, leftMinutes: 10, rightMinutes: 8 } as const,
			'18 min · L10/R8'
		],
		['a diaper', { kind: 'diaper', diaperType: 'poop', size: 'large' } as const, 'Large Poop'],
		['vitamin D', { kind: 'vitaminD', drops: 5 } as const, '5 drops']
	])('describes %s without naming it, since the row icon does that', (_label, detail, expected) => {
		expect(formatEventDescription(detail)).toBe(expected);
	});

	// A session crossing midnight leads with the day's share, the part the day's totals count.
	it('leads a midnight-crossing session with its share of the day', () => {
		expect(formatEventDescription({ kind: 'sleep', durationMinutes: 70 }, 40)).toBe(
			'40 min (1h 10m)'
		);
		expect(
			formatEventDescription(
				{ kind: 'breastfeed', durationMinutes: 18, leftMinutes: 10, rightMinutes: 8 },
				5
			)
		).toBe('5 min (18 min) · L10/R8');
	});
});

describe('formatEventTime', () => {
	function event(overrides: Partial<TimelineEvent>): TimelineEvent {
		return {
			id: 'e1',
			at: '2026-07-30T12:00:00Z',
			endedAt: null,
			detail: { kind: 'sleep', durationMinutes: 90 },
			loggedByInitial: 'A',
			dayMinutes: null,
			...overrides
		};
	}

	it('renders a range for a finished durational event', () => {
		expect(formatEventTime(event({ endedAt: '2026-07-30T13:30:00Z' }))).toBe('14:00–15:30');
	});

	it('renders an open-ended range while a sleep is still running', () => {
		expect(formatEventTime(event({ endedAt: null }))).toBe('14:00 –');
	});

	it('renders an open-ended range while a breastfeed is still running', () => {
		const running = event({
			detail: { kind: 'breastfeed', durationMinutes: 10, leftMinutes: 10, rightMinutes: 0 },
			endedAt: null
		});

		expect(formatEventTime(running)).toBe('14:00 –');
	});

	it('renders a range for a finished breastfeed', () => {
		const finished = event({
			detail: { kind: 'breastfeed', durationMinutes: 18, leftMinutes: 10, rightMinutes: 8 },
			endedAt: '2026-07-30T12:18:00Z'
		});

		expect(formatEventTime(finished)).toBe('14:00–14:18');
	});

	// The backend stores EndTime == StartTime for the instant kinds, so keying the shape off the
	// timestamp instead of the kind would render these as a zero-length range ("14:00–14:00").
	it.each([
		['a bottle', { kind: 'bottle', amountMl: 90 } as const],
		['a diaper', { kind: 'diaper', diaperType: 'pee', size: 'small' } as const],
		['a vitamin D dose', { kind: 'vitaminD', drops: 5 } as const]
	])('renders %s as a bare instant, not a zero-length range', (_label, detail) => {
		const instant = event({ detail, endedAt: '2026-07-30T12:00:00Z' });

		expect(formatEventTime(instant)).toBe('14:00');
	});
});

describe('formatSleepTotal', () => {
	it('formats today’s total as hours and minutes', () => {
		expect(formatSleepTotal(402)).toBe('6h 42m');
	});

	it('drops the hours below one', () => {
		expect(formatSleepTotal(45)).toBe('45 min');
	});

	it('shows the empty marker for a day with no sleep yet', () => {
		expect(formatSleepTotal(0)).toBe('—');
	});
});

describe('formatHourAxisLabel', () => {
	it.each([
		['the origin', 0, '0h'],
		['whole hours', 240, '4h'],
		['a long day', 1440, '24h'],
		['a half-hour step', 30, '30 min'],
		['an hour and a half', 90, '1h 30m']
	])('formats %s', (_, minutes, expected) => {
		expect(formatHourAxisLabel(minutes)).toBe(expected);
	});
});

describe('formatFeedTotal', () => {
	function totals(overrides: Partial<DailyTotals> = {}): DailyTotals {
		return {
			sleepMinutes: 0,
			sleepCount: 0,
			breastfeedMinutes: 0,
			bottleMl: 0,
			feedCount: 0,
			...overrides
		};
	}

	// The two units stay separate on purpose — they are not addable — but they do share a line,
	// with breast minutes first: time fed is the number a caregiver reaches for before volume.
	it('leads with breast minutes and follows with millilitres on a mixed day', () => {
		expect(formatFeedTotal(totals({ breastfeedMinutes: 65, bottleMl: 180 }))).toBe(
			'1h 05m · 180 ml'
		);
	});

	it('drops the millilitres on a breast-only day', () => {
		expect(formatFeedTotal(totals({ breastfeedMinutes: 65 }))).toBe('1h 05m');
	});

	it('drops the minutes on a bottle-only day', () => {
		expect(formatFeedTotal(totals({ bottleMl: 180 }))).toBe('180 ml');
	});

	// Only reachable through a feed logged at zero of both units — the card drops the feed row
	// outright on a day with no feeds at all.
	it('shows the empty marker when both units are zero', () => {
		expect(formatFeedTotal(totals({ feedCount: 1 }))).toBe('—');
	});
});

// Swedish output, at the one layer that actually assembles it. Everything else in this file runs
// under the suite-wide `en` pin (`src/test-setup.ts`); these switch the locale deliberately and put
// it back afterwards.
//
// The point is not to re-test the formatting logic — that is locale-independent and covered above —
// but to pin the copy conventions the Swedish dictionary was written to, which are otherwise just
// strings in a file that nothing reads back. A duration silently becoming "1h 24m" or an age
// "5mo 2w" in a Swedish UI is exactly the kind of regression a type-checked dictionary cannot catch.
describe('Swedish formatting', () => {
	afterEach(() => {
		setLocale('en');
	});

	it('formats a midnight-crossing session’s share of the day', () => {
		setLocale('sv');

		expect(formatEventDescription({ kind: 'sleep', durationMinutes: 128 }, 102)).toBe(
			'1 h 42 min (2 h 08 min)'
		);
	});

	// The same three inputs the English cases above use, so the two sets can be read side by side.
	it('formats durations with Swedish unit abbreviations', () => {
		setLocale('sv');

		expect(formatDuration(55 * MINUTE)).toBe('55 min');
		expect(formatDuration(180 * MINUTE)).toBe('3 h');
		expect(formatDuration(84 * MINUTE)).toBe('1 h 24 min');
	});

	it('formats hour-axis labels with the Swedish hour abbreviation', () => {
		setLocale('sv');

		expect(formatHourAxisLabel(0)).toBe('0 h');
		expect(formatHourAxisLabel(480)).toBe('8 h');
		expect(formatHourAxisLabel(30)).toBe('30 min');
	});

	it('formats relative time with the Swedish trailing "sedan"', () => {
		setLocale('sv');

		expect(formatRelativeTime('2026-07-30T13:05:00Z', new Date('2026-07-30T14:00:00Z'))).toBe(
			'55 min sedan'
		);
	});

	// Same birth date and same rungs as the English ladder above, so a coarsening rule that only
	// works in one locale shows up as a difference between the two lists.
	it('formats ages with Swedish unit abbreviations, coarsening the same way', () => {
		setLocale('sv');

		expect(formatBabyAge('2026-07-30', new Date(2026, 6, 30, 12, 0))).toBe('Nyfödd');
		expect(formatBabyAge('2026-07-30', new Date(2026, 7, 12, 12, 0))).toBe('13 d');
		expect(formatBabyAge('2026-07-30', new Date(2026, 7, 15, 12, 0))).toBe('2 v 2 d');
		expect(formatBabyAge('2026-07-30', new Date(2026, 11, 14, 12, 0))).toBe('4 mån 2 v');
		expect(formatBabyAge('2026-07-30', new Date(2028, 10, 30, 12, 0))).toBe('2 år 4 mån');
	});

	it('formats an age on a given date in Swedish too', () => {
		setLocale('sv');

		expect(formatBabyAgeOn('2026-07-30', '2026-07-30')).toBe('Nyfödd');
		expect(formatBabyAgeOn('2026-07-30', '2026-10-03')).toBe('9 v 2 d');
	});

	// Swedish adjectives agree with gender ("liten kiss" but "litet bajs"), so the sized-diaper key
	// reorders instead of prefixing the size the way English does.
	it('names a sized diaper without adjective agreement', () => {
		setLocale('sv');

		expect(formatDiaperType('pee', 'small')).toBe('Kiss · liten');
		expect(formatDiaperType('poop', 'large')).toBe('Bajs · stor');
	});
});

describe('formatDiaperBreakdown', () => {
	it('names pee and poop only, when there were no empty changes', () => {
		expect(formatDiaperBreakdown({ total: 8, pee: 5, poop: 3, empty: 0 })).toBe('5 pee · 3 poop');
	});

	it('appends the empty changes when there were some', () => {
		expect(formatDiaperBreakdown({ total: 10, pee: 5, poop: 3, empty: 2 })).toBe(
			'5 pee · 3 poop · 2 empty'
		);
	});
});
