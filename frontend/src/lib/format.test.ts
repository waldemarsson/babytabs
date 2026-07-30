// The suite pins TZ=Europe/Stockholm (see vite.config.ts), so every local-time expectation below
// is CEST (UTC+2) for these July dates. Deliberately not UTC: `formatBabyAge` reconciles a UTC
// calendar birth date against a local-time `now`, and at UTC that reconciliation is a no-op.
import { describe, expect, it } from 'vitest';
import {
	formatBabyAge,
	formatBirthDate,
	formatClockTime,
	formatDiaperType,
	formatDuration,
	formatElapsedSince,
	formatEventDescription,
	formatEventTime,
	formatFeedSummary,
	formatRelativeTime,
	formatTimer,
	fromDatetimeLocalValue,
	greeting,
	sortedBreastSides,
	toDatetimeLocalValue
} from '$lib/format';
import type { TimelineEvent } from '$lib/types';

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
	it('renders a 24-hour local clock time', () => {
		expect(formatClockTime('2026-07-30T12:05:00Z')).toBe('14:05');
	});

	it('converts an instant to a local datetime-local input value', () => {
		expect(toDatetimeLocalValue('2026-07-30T12:05:00Z')).toBe('2026-07-30T14:05');
	});

	it('round-trips a datetime-local input value back to an instant', () => {
		expect(fromDatetimeLocalValue('2026-07-30T14:05')).toBe('2026-07-30T12:05:00.000Z');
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
	it('names the feed type, since the stat card carries no icon', () => {
		expect(formatFeedSummary({ kind: 'bottle', amountMl: 90 })).toBe('Bottle 90 ml');
		expect(
			formatFeedSummary({
				kind: 'breastfeed',
				durationMinutes: 18,
				leftMinutes: 10,
				rightMinutes: 8
			})
		).toBe('Breast · L10/R8');
	});
});

describe('formatDiaperType', () => {
	it('maps each type to its label', () => {
		expect(formatDiaperType('pee')).toBe('Pee');
		expect(formatDiaperType('poop')).toBe('Poop');
		expect(formatDiaperType('both')).toBe('Both');
		expect(formatDiaperType('nothing')).toBe('Nothing');
	});
});

describe('formatBirthDate', () => {
	it('renders a calendar date without letting the local zone shift it', () => {
		expect(formatBirthDate('2026-06-14')).toBe('Jun 14, 2026');
	});
});

describe('formatBabyAge', () => {
	it.each([
		['the birth date itself', new Date(2026, 6, 30, 12, 0), 'Newborn'],
		['one day', new Date(2026, 6, 31, 12, 0), '1d'],
		['six days', new Date(2026, 7, 5, 12, 0), '6d'],
		['seven days', new Date(2026, 7, 6, 12, 0), '1w'],
		['twenty-nine days', new Date(2026, 7, 28, 12, 0), '4w'],
		['thirty days', new Date(2026, 7, 29, 12, 0), '1mo']
	])('reports %s', (_label, now, expected) => {
		expect(formatBabyAge('2026-07-30', now)).toBe(expected);
	});

	it('never reports a negative age for a future birth date', () => {
		expect(formatBabyAge('2026-08-30', new Date(2026, 6, 30, 12, 0))).toBe('Newborn');
	});

	// The reconciliation this function exists for: just after local midnight, the instant is still
	// "yesterday" in UTC. Comparing the UTC calendar day of `now` against the birth date would
	// report Newborn a day late. This assertion is a no-op under TZ=UTC.
	it('uses the local calendar day of `now`, not its UTC day', () => {
		expect(formatBabyAge('2026-07-30', new Date(2026, 6, 30, 0, 30))).toBe('Newborn');
		expect(formatBabyAge('2026-07-30', new Date(2026, 6, 31, 0, 30))).toBe('1d');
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
		['a diaper', { kind: 'diaper', diaperType: 'poop' } as const, 'Poop']
	])('describes %s without naming it, since the row icon does that', (_label, detail, expected) => {
		expect(formatEventDescription(detail)).toBe(expected);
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
		['a diaper', { kind: 'diaper', diaperType: 'pee' } as const]
	])('renders %s as a bare instant, not a zero-length range', (_label, detail) => {
		const instant = event({ detail, endedAt: '2026-07-30T12:00:00Z' });

		expect(formatEventTime(instant)).toBe('14:00');
	});
});
