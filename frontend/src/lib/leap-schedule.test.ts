import { describe, expect, it } from 'vitest';
import {
	buildLeapStates,
	cardLeap,
	leapOrigin,
	LEAP_WINDOWS,
	UPCOMING_LOOKAHEAD_DAYS,
	type LeapMark
} from '#lib/leap-schedule.js';

const ORIGIN = '2026-01-01';

/** The Stockholm calendar date `days` after the origin — how these tests express a baby's age. */
function dayAfterOrigin(days: number): string {
	const at = new Date(`${ORIGIN}T00:00:00Z`);
	at.setUTCDate(at.getUTCDate() + days);
	return at.toISOString().slice(0, 10);
}

function statusOn(day: number, leapNumber: number, marks: Partial<Record<number, LeapMark>> = {}) {
	return buildLeapStates(ORIGIN, marks, dayAfterOrigin(day)).find(
		(state) => state.number === leapNumber
	)!.status;
}

describe('the catalogue', () => {
	it('has ten leaps, numbered 1 to 10 in ascending order', () => {
		expect(LEAP_WINDOWS.map((window) => window.number)).toEqual([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
	});

	// A window that started before the previous one ended would make two leaps ongoing at once,
	// which the Today card has no way to show.
	it('never overlaps two bounded windows', () => {
		for (let i = 1; i < LEAP_WINDOWS.length; i++) {
			const previous = LEAP_WINDOWS[i - 1]!;
			const current = LEAP_WINDOWS[i]!;
			if (previous.endDay !== null) {
				expect(current.startDay).toBeGreaterThan(previous.endDay);
			}
		}
	});

	it('leaves exactly the two leaps the source gives no duration for open-ended', () => {
		const openEnded = LEAP_WINDOWS.filter((window) => window.endDay === null);
		expect(openEnded.map((window) => window.number)).toEqual([9, 10]);
	});
});

describe('leapOrigin', () => {
	// The whole reason the due date is collected: leaps are counted from it, so a preterm baby's
	// timeline shifts by however early they arrived.
	it('prefers the due date', () => {
		expect(leapOrigin('2026-06-14', '2026-07-12')).toBe('2026-07-12');
	});

	it('falls back to the birth date when no due date was given', () => {
		expect(leapOrigin('2026-06-14', null)).toBe('2026-06-14');
		expect(leapOrigin('2026-06-14', undefined)).toBe('2026-06-14');
	});

	it('shifts every window by the gap between the two dates', () => {
		const fromBirth = buildLeapStates('2026-06-14', {}, '2026-06-14');
		const fromDue = buildLeapStates('2026-07-12', {}, '2026-06-14');

		expect(fromBirth[0]!.startsOn).toBe('2026-07-12');
		expect(fromDue[0]!.startsOn).toBe('2026-08-09');
	});
});

describe('derived status at each window boundary', () => {
	// Every bounded leap, at the days that matter: before it opens, the day it opens, the day it
	// closes, and the day after. A table rather than prose because the catalogue is a table.
	it.each(LEAP_WINDOWS.filter((window) => window.endDay !== null))(
		'leap $number opens on day $startDay and closes on day $endDay',
		({ number, startDay, endDay }) => {
			expect(statusOn(startDay - 1, number)).toBe('upcoming');
			expect(statusOn(startDay, number)).toBe('ongoing');
			expect(statusOn(endDay!, number)).toBe('ongoing');
			expect(statusOn(endDay! + 1, number)).toBe('past');
		}
	);
});

describe('open-ended leaps', () => {
	it('keeps leap 9 ongoing until leap 10 opens', () => {
		expect(statusOn(448, 9)).toBe('ongoing');
		expect(statusOn(524, 9)).toBe('ongoing');
		expect(statusOn(525, 9)).toBe('ongoing');
		expect(statusOn(526, 9)).toBe('past');
	});

	// Leap 10 has no successor and the source gives it no end, so inventing one would be a claim the
	// source does not make. It is closed by a caregiver marking it, not by the calendar.
	it('never ages leap 10 out', () => {
		expect(statusOn(525, 10)).toBe('ongoing');
		expect(statusOn(2000, 10)).toBe('ongoing');
	});

	it('reports no end date for the open-ended leaps', () => {
		const states = buildLeapStates(ORIGIN, {}, dayAfterOrigin(0));
		expect(states.find((state) => state.number === 9)!.endsOn).toBeNull();
		expect(states.find((state) => state.number === 10)!.endsOn).toBeNull();
		expect(states.find((state) => state.number === 1)!.endsOn).toBe(dayAfterOrigin(32));
	});
});

describe('a mark overrides the derived status', () => {
	it('makes a leap in progress before its window opens', () => {
		expect(statusOn(0, 5)).toBe('upcoming');
		expect(statusOn(0, 5, { 5: 'inProgress' })).toBe('inProgress');
	});

	it('makes a leap completed while its window is still open', () => {
		expect(statusOn(190, 5)).toBe('ongoing');
		expect(statusOn(190, 5, { 5: 'completed' })).toBe('completed');
	});

	it('holds even long after the window has closed', () => {
		expect(statusOn(1000, 5)).toBe('past');
		expect(statusOn(1000, 5, { 5: 'inProgress' })).toBe('inProgress');
	});

	it('leaves unmarked leaps deriving normally', () => {
		const states = buildLeapStates(ORIGIN, { 5: 'completed' }, dayAfterOrigin(190));
		expect(states.find((state) => state.number === 5)!.status).toBe('completed');
		expect(states.find((state) => state.number === 4)!.status).toBe('past');
		expect(states.find((state) => state.number === 6)!.status).toBe('upcoming');
	});
});

describe('cardLeap', () => {
	function cardOn(day: number, marks: Partial<Record<number, LeapMark>> = {}) {
		return cardLeap(buildLeapStates(ORIGIN, marks, dayAfterOrigin(day)));
	}

	it('shows an ongoing leap', () => {
		expect(cardOn(28)?.number).toBe(1);
	});

	it('shows an upcoming leap once it is inside the lookahead', () => {
		expect(cardOn(28 - UPCOMING_LOOKAHEAD_DAYS)?.number).toBe(1);
	});

	it('shows nothing the day before the lookahead opens', () => {
		expect(cardOn(28 - UPCOMING_LOOKAHEAD_DAYS - 1)).toBeNull();
	});

	it('shows nothing in the gaps between leaps', () => {
		// Day 100: leap 3 closed on 81, leap 4 opens on 126 — well outside the lookahead.
		expect(cardOn(100)).toBeNull();
	});

	// The one bounded overlap the 14-day lookahead creates: leap 2 runs to day 65 while leap 3
	// opens on 77, so from day 63 both qualify. A 7-day lookahead would not have produced this.
	it('prefers the ongoing leap when the next is already upcoming', () => {
		const day63 = buildLeapStates(ORIGIN, {}, dayAfterOrigin(63));
		expect(day63.find((state) => state.number === 2)!.status).toBe('ongoing');
		expect(day63.find((state) => state.number === 3)!.status).toBe('upcoming');
		expect(day63.find((state) => state.number === 3)!.daysUntilStart).toBeLessThanOrEqual(
			UPCOMING_LOOKAHEAD_DAYS
		);

		expect(cardLeap(day63)?.number).toBe(2);
	});

	it('treats an in-progress mark as ongoing, even before the window', () => {
		expect(cardOn(0, { 7: 'inProgress' })?.number).toBe(7);
	});

	it('drops a completed leap even while its window is open', () => {
		expect(cardOn(28)?.number).toBe(1);
		expect(cardOn(28, { 1: 'completed' })).toBeNull();
	});

	it('shows nothing for a newborn, whose first leap is still a fortnight off', () => {
		expect(cardOn(0)).toBeNull();
	});

	// Leap 10 never ages out, so an old-enough baby always has a card unless it is marked.
	it('shows leap 10 indefinitely until it is marked completed', () => {
		expect(cardOn(2000)?.number).toBe(10);
		expect(cardOn(2000, { 10: 'completed' })).toBeNull();
	});
});

describe('calendar arithmetic', () => {
	// The dates a caregiver reads come from this arithmetic, so a month-rollover or leap-year bug
	// would show up as a window opening on the wrong day.
	it('rolls over months and leap days', () => {
		const states = buildLeapStates('2028-02-20', {}, '2028-02-20');
		expect(states[0]!.startsOn).toBe('2028-03-19');
	});

	it('counts age across a year boundary', () => {
		const states = buildLeapStates('2026-12-20', {}, '2027-01-17');
		expect(states[0]!.daysUntilStart).toBe(0);
		expect(states[0]!.status).toBe('ongoing');
	});

	// Both DST transitions fall inside a typical leap timeline. Calendar-date subtraction must not
	// drift by the hour a Stockholm day gains or loses.
	it('is unaffected by daylight-saving transitions', () => {
		const states = buildLeapStates('2026-03-01', {}, '2026-03-29');
		expect(states[0]!.daysUntilStart).toBe(0);
		expect(states[0]!.startsOn).toBe('2026-03-29');
	});
});
