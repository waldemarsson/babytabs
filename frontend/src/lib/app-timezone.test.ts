import { describe, expect, it } from 'vitest';
import {
	APP_TIME_ZONE,
	appDateParts,
	appDateString,
	appHour,
	previousDateString,
	timelineDates
} from './app-timezone';

// The harness pins the simulated device zone to Pacific/Auckland (`TEST_DEVICE_ZONE` in
// vite.config.ts) precisely so these assertions can fail: Auckland is 10–12 hours ahead of
// Stockholm, so any helper that quietly reads the device zone lands on a different calendar date
// rather than a plausible wrong hour.
describe('appDateString', () => {
	it('returns the Stockholm date, not the UTC date, late in the UTC day', () => {
		// 22:30 UTC in July is 00:30 the next day in Stockholm (CEST) — where `toISOString()` and
		// the app disagree.
		expect(appDateString(new Date('2026-07-15T22:30:00Z'))).toBe('2026-07-16');
	});

	it('returns the Stockholm date, not the device date, when the device is a day ahead', () => {
		// 21:00 UTC is 23:00 in Stockholm on the 15th, but already 09:00 on the 16th in Auckland.
		expect(appDateString(new Date('2026-07-15T21:00:00Z'))).toBe('2026-07-15');
	});

	it('returns the Stockholm date, not the device date, at the far end of the same offset', () => {
		// 23:30 UTC on the 15th is 01:30 on the 16th in Stockholm, and 11:30 on the 16th in
		// Auckland — both ahead, so this pins the offset rather than just the direction.
		expect(appDateString(new Date('2026-07-15T23:30:00Z'))).toBe('2026-07-16');
	});

	it('is correct across the spring-forward transition', () => {
		// Stockholm jumps 02:00 -> 03:00 on 2026-03-29; the day still starts at 23:00 UTC on the 28th.
		expect(appDateString(new Date('2026-03-28T22:59:59Z'))).toBe('2026-03-28');
		expect(appDateString(new Date('2026-03-28T23:00:00Z'))).toBe('2026-03-29');
		expect(appDateString(new Date('2026-03-29T21:59:59Z'))).toBe('2026-03-29');
		expect(appDateString(new Date('2026-03-29T22:00:00Z'))).toBe('2026-03-30');
	});

	it('is correct across the fall-back transition, including the repeated hour', () => {
		// Stockholm repeats 02:00-03:00 on 2026-10-25. Both passes through 02:30 local — 00:30 UTC
		// (CEST) and 01:30 UTC (CET) — are still the 25th.
		expect(appDateString(new Date('2026-10-24T21:59:59Z'))).toBe('2026-10-24');
		expect(appDateString(new Date('2026-10-24T22:00:00Z'))).toBe('2026-10-25');
		expect(appDateString(new Date('2026-10-25T00:30:00Z'))).toBe('2026-10-25');
		expect(appDateString(new Date('2026-10-25T01:30:00Z'))).toBe('2026-10-25');
		expect(appDateString(new Date('2026-10-25T22:59:59Z'))).toBe('2026-10-25');
		expect(appDateString(new Date('2026-10-25T23:00:00Z'))).toBe('2026-10-26');
	});

	it('zero-pads single-digit months and days', () => {
		expect(appDateString(new Date('2026-01-05T12:00:00Z'))).toBe('2026-01-05');
	});
});

describe('appHour', () => {
	it('returns the Stockholm clock hour while the device is Auckland', () => {
		// 13:00 UTC in July is 15:00 in Stockholm (CEST, +2) but already 01:00 the next day in
		// Auckland (NZST, +12) — a device-zone leak would report 1, not 15.
		expect(appHour(new Date('2026-07-15T13:00:00Z'))).toBe(15);
	});

	it('reports Stockholm midnight as 0, not 24', () => {
		// 22:00 UTC on the 14th is 00:00 Stockholm on the 15th (CEST). This is the `hourCycle` trap:
		// `hour12: false`'s midnight spelling is locale-dependent and can come back as "24".
		expect(appHour(new Date('2026-07-14T22:00:00Z'))).toBe(0);
	});

	it('reports the hour of the next Stockholm day, consistent with appDateString', () => {
		// Same instant as the appDateString case above: 22:30 UTC on the 15th is already 00:30 on
		// the 16th in Stockholm.
		const at = new Date('2026-07-15T22:30:00Z');
		expect(appDateString(at)).toBe('2026-07-16');
		expect(appHour(at)).toBe(0);
	});

	it('is correct across the spring-forward transition (2026-03-29)', () => {
		// Stockholm jumps 02:00 -> 03:00 at 01:00 UTC; 02:00-03:00 local never happens.
		expect(appHour(new Date('2026-03-29T00:59:00Z'))).toBe(1);
		expect(appHour(new Date('2026-03-29T01:00:00Z'))).toBe(3);
		// A fixed +1h (CET) assumption fails here: the day is already on CEST (+2) by noon.
		expect(appHour(new Date('2026-03-28T12:00:00Z'))).toBe(13);
		expect(appHour(new Date('2026-03-29T12:00:00Z'))).toBe(14);
	});

	it('is correct across the fall-back transition (2026-10-25)', () => {
		// A fixed +2h (CEST) assumption fails here: the day is already back on CET (+1) by noon.
		expect(appHour(new Date('2026-10-24T12:00:00Z'))).toBe(14);
		expect(appHour(new Date('2026-10-25T12:00:00Z'))).toBe(13);
		// The repeated local hour, both passes: 00:30 UTC is still CEST, 01:30 UTC is already CET.
		expect(appHour(new Date('2026-10-25T00:30:00Z'))).toBe(2);
		expect(appHour(new Date('2026-10-25T01:30:00Z'))).toBe(2);
	});
});

describe('previousDateString', () => {
	it.each([
		['2026-07-16', '2026-07-15'],
		// Month boundary.
		['2026-07-01', '2026-06-30'],
		// Year boundary.
		['2026-01-01', '2025-12-31'],
		// Leap day, and the day after it.
		['2028-02-29', '2028-02-28'],
		['2028-03-01', '2028-02-29'],
		// Non-leap February.
		['2026-03-01', '2026-02-28'],
		// Both DST transition days — a 24-hour subtraction lands on the wrong date here.
		['2026-03-29', '2026-03-28'],
		['2026-03-30', '2026-03-29'],
		['2026-10-25', '2026-10-24'],
		['2026-10-26', '2026-10-25']
	])('maps %s to %s', (date, expected) => {
		expect(previousDateString(date)).toBe(expected);
	});
});

describe('previousDateString input guard', () => {
	// Two distinct rejection paths: the wrong shape, and the right shape with impossible parts.
	it.each([['nonsense'], ['2026-7-1'], ['2026-07'], [''], ['2026-13-45'], ['2026-00-10']])(
		'rejects %o with an error naming the function and the input',
		(bad) => {
			expect(() => previousDateString(bad)).toThrow(/previousDateString expects a YYYY-MM-DD/);
		}
	);
});

describe('appDateParts', () => {
	it('splits the Stockholm date into 1-based numeric parts', () => {
		expect(appDateParts(new Date('2026-01-05T12:00:00Z'))).toEqual({
			year: 2026,
			month: 1,
			day: 5
		});
	});

	it('reports the Stockholm day, not the host one', () => {
		// 00:30 Stockholm on the 16th; the Auckland device is on the 16th at 10:30 but the UTC day is
		// still the 15th, so a `getDate()`-based version would be a day out.
		expect(appDateParts(new Date('2026-07-15T22:30:00Z'))).toEqual({
			year: 2026,
			month: 7,
			day: 16
		});
	});

	it('agrees with appDateString', () => {
		const at = new Date('2026-12-31T23:30:00Z');
		const { year, month, day } = appDateParts(at);

		expect(`${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`).toBe(
			appDateString(at)
		);
	});
});

describe('timelineDates', () => {
	it('returns exactly two dates, newest first', () => {
		expect(timelineDates(new Date('2026-07-15T12:00:00Z'))).toEqual(['2026-07-15', '2026-07-14']);
	});

	it('uses the Stockholm day, not the UTC one, in the small hours', () => {
		// 00:30 Stockholm on the 16th, while UTC is still on the 15th and Auckland on the 16th at
		// 10:30. Fetching the UTC pair here would label a whole day wrong on screen.
		expect(timelineDates(new Date('2026-07-15T22:30:00Z'))).toEqual(['2026-07-16', '2026-07-15']);
	});

	it('rolls back across a month and year boundary', () => {
		expect(timelineDates(new Date('2027-01-01T12:00:00Z'))).toEqual(['2027-01-01', '2026-12-31']);
	});

	it('steps one calendar day across a DST transition, not 24 hours', () => {
		expect(timelineDates(new Date('2026-10-25T12:00:00Z'))).toEqual(['2026-10-25', '2026-10-24']);
		expect(timelineDates(new Date('2026-03-29T12:00:00Z'))).toEqual(['2026-03-29', '2026-03-28']);
	});
});

describe('APP_TIME_ZONE', () => {
	it('is the Stockholm IANA id', () => {
		expect(APP_TIME_ZONE).toBe('Europe/Stockholm');
	});
});
