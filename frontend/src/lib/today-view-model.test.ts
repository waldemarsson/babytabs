import { describe, expect, it } from 'vitest';
import type { EventResponse, TodayResponse } from '$lib/events';
import {
	buildTodayViewModel,
	splitByLocalDay,
	toTodayScreenLayout,
	utcDatesForLocalDays,
	type TodayViewModel
} from '$lib/today-view-model';
import type { DiaperType, TimelineEvent } from '$lib/types';

const NO_DIAPERS = { total: 0, pee: 0, poop: 0, nothing: 0 };

function today(overrides: Partial<TodayResponse> = {}): TodayResponse {
	return {
		lastSleep: null,
		lastFeed: null,
		lastDiaper: null,
		suggestedNextBreastSide: null,
		diaperCounts: NO_DIAPERS,
		...overrides
	};
}

function event(overrides: Partial<EventResponse> = {}): EventResponse {
	return {
		id: 'e1',
		type: 'feed',
		startTime: '2026-07-30T12:05:00Z',
		endTime: '2026-07-30T12:05:00Z',
		notes: null,
		detail: { kind: 'bottle', amountMl: 90 },
		loggedByName: 'Ada',
		...overrides
	};
}

describe('buildTodayViewModel', () => {
	it('reports a genuinely empty day as empty', () => {
		const model = buildTodayViewModel(today(), []);

		expect(model).toMatchObject({
			awakeSince: null,
			activeBreastfeed: null,
			lastSleep: null,
			lastFeed: null,
			lastDiaper: null,
			events: []
		});
	});

	describe('last sleep', () => {
		it('reports a finished sleep', () => {
			const model = buildTodayViewModel(
				today({
					lastSleep: {
						eventId: 's1',
						isActive: false,
						startedAt: '2026-07-30T13:00:00Z',
						endedAt: '2026-07-30T14:30:00Z',
						durationMinutes: 90
					}
				}),
				[]
			);

			expect(model.lastSleep).toEqual({
				durationMinutes: 90,
				endedAt: '2026-07-30T14:30:00Z'
			});
		});

		it('reports no last sleep while one is still running', () => {
			const model = buildTodayViewModel(
				today({
					lastSleep: {
						eventId: 's1',
						isActive: true,
						startedAt: '2026-07-30T13:00:00Z',
						endedAt: null,
						durationMinutes: null
					}
				}),
				[]
			);

			expect(model.lastSleep).toBeNull();
		});

		it('falls back to the start time when a finished sleep carries no end', () => {
			const model = buildTodayViewModel(
				today({
					lastSleep: {
						eventId: 's1',
						isActive: false,
						startedAt: '2026-07-30T13:00:00Z',
						endedAt: null,
						durationMinutes: null
					}
				}),
				[]
			);

			expect(model.lastSleep).toEqual({
				durationMinutes: 0,
				endedAt: '2026-07-30T13:00:00Z'
			});
		});
	});

	describe('last feed', () => {
		it('reports a bottle', () => {
			const model = buildTodayViewModel(
				today({ lastFeed: { kind: 'bottle', at: '2026-07-30T12:05:00Z', amountMl: 90 } }),
				[]
			);

			expect(model.lastFeed).toEqual({
				detail: { kind: 'bottle', amountMl: 90 },
				at: '2026-07-30T12:05:00Z'
			});
			expect(model.activeBreastfeed).toBeNull();
		});

		it('totals both sides of a finished breastfeed', () => {
			const model = buildTodayViewModel(
				today({
					lastFeed: {
						kind: 'breastfeed',
						eventId: 'f1',
						at: '2026-07-30T12:05:00Z',
						isActive: false,
						leftMinutes: 10,
						rightMinutes: 8,
						currentSide: null,
						currentSideStartedAt: null,
						isPaused: false
					}
				}),
				[]
			);

			expect(model.lastFeed?.detail).toEqual({
				kind: 'breastfeed',
				durationMinutes: 18,
				leftMinutes: 10,
				rightMinutes: 8
			});
			expect(model.activeBreastfeed).toBeNull();
		});

		it('reports a running breastfeed as active instead of as a last feed', () => {
			const model = buildTodayViewModel(
				today({
					lastFeed: {
						kind: 'breastfeed',
						eventId: 'f1',
						at: '2026-07-30T12:05:00Z',
						isActive: true,
						leftMinutes: 10,
						rightMinutes: 0,
						currentSide: 'left',
						currentSideStartedAt: '2026-07-30T12:05:00Z',
						isPaused: false
					}
				}),
				[]
			);

			// The two slots are mutually exclusive: the Today page renders the live session in the
			// last-feed slot, so populating both would double-render it.
			expect(model.lastFeed).toBeNull();
			expect(model.activeBreastfeed).toEqual({
				currentSide: 'left',
				currentSideStartedAt: '2026-07-30T12:05:00Z',
				isPaused: false
			});
		});

		it('reports no active breastfeed when a running session has no current side', () => {
			const model = buildTodayViewModel(
				today({
					lastFeed: {
						kind: 'breastfeed',
						eventId: 'f1',
						at: '2026-07-30T12:05:00Z',
						isActive: true,
						leftMinutes: 10,
						rightMinutes: 0,
						currentSide: null,
						currentSideStartedAt: null,
						isPaused: false
					}
				}),
				[]
			);

			expect(model.activeBreastfeed).toBeNull();
		});
	});

	describe('timeline events', () => {
		it('maps an event onto the timeline shape', () => {
			const model = buildTodayViewModel(today(), [event()]);

			expect(model.events).toEqual([
				{
					id: 'e1',
					at: '2026-07-30T12:05:00Z',
					endedAt: '2026-07-30T12:05:00Z',
					detail: { kind: 'bottle', amountMl: 90 },
					loggedByInitial: 'A'
				}
			]);
		});

		it('drops the end time of a still-running event', () => {
			const model = buildTodayViewModel(today(), [
				event({
					type: 'sleep',
					endTime: '2026-07-30T14:00:00Z',
					detail: { kind: 'sleep', durationMinutes: 60, isActive: true }
				})
			]);

			expect(model.events[0]!.endedAt).toBeNull();
		});

		it('keeps the end time of a finished event', () => {
			const model = buildTodayViewModel(today(), [
				event({
					type: 'sleep',
					endTime: '2026-07-30T14:00:00Z',
					detail: { kind: 'sleep', durationMinutes: 60, isActive: false }
				})
			]);

			expect(model.events[0]!.endedAt).toBe('2026-07-30T14:00:00Z');
		});

		// The timeline's own detail mapping, distinct from the lastFeed path above: a field
		// transposed here renders as "18 min · L0/R0" with nothing else failing.
		it('carries every minute field of a breastfeed through to the timeline', () => {
			const model = buildTodayViewModel(today(), [
				event({
					endTime: '2026-07-30T12:23:00Z',
					detail: {
						kind: 'breastfeed',
						durationMinutes: 18,
						leftMinutes: 10,
						rightMinutes: 8,
						isActive: false
					}
				})
			]);

			expect(model.events[0]!.detail).toEqual({
				kind: 'breastfeed',
				durationMinutes: 18,
				leftMinutes: 10,
				rightMinutes: 8
			});
		});

		it('carries a diaper type through to the timeline', () => {
			const model = buildTodayViewModel(today(), [
				event({ type: 'diaper', detail: { kind: 'diaper', diaperType: 'both' } })
			]);

			expect(model.events[0]!.detail).toEqual({ kind: 'diaper', diaperType: 'both' });
		});

		it('carries a sleep duration through to the timeline', () => {
			const model = buildTodayViewModel(today(), [
				event({
					type: 'sleep',
					endTime: '2026-07-30T13:05:00Z',
					detail: { kind: 'sleep', durationMinutes: 60, isActive: false }
				})
			]);

			expect(model.events[0]!.detail).toEqual({ kind: 'sleep', durationMinutes: 60 });
		});

		it('uppercases the logger initial', () => {
			const model = buildTodayViewModel(today(), [event({ loggedByName: 'ada' })]);

			expect(model.events[0]!.loggedByInitial).toBe('A');
		});

		it.each([
			['a missing name', null],
			['an empty name', '']
		])('falls back to "?" for %s', (_label, loggedByName) => {
			const model = buildTodayViewModel(today(), [event({ loggedByName })]);

			expect(model.events[0]!.loggedByInitial).toBe('?');
		});

		it('keeps yesterday in its own section rather than merging it into today', () => {
			const model = buildTodayViewModel(
				today(),
				[event({ id: 'today-1' })],
				[event({ id: 'yesterday-1', startTime: '2026-07-29T22:00:00Z' })]
			);

			expect(model.events.map((e) => e.id)).toEqual(['today-1']);
			expect(model.yesterdayEvents.map((e) => e.id)).toEqual(['yesterday-1']);
		});

		it('maps yesterday through the same shape as today', () => {
			const model = buildTodayViewModel(
				today(),
				[],
				[
					event({
						type: 'sleep',
						endTime: '2026-07-29T23:00:00Z',
						detail: { kind: 'sleep', durationMinutes: 60, isActive: true },
						loggedByName: 'ada'
					})
				]
			);

			expect(model.yesterdayEvents[0]).toMatchObject({
				endedAt: null,
				detail: { kind: 'sleep', durationMinutes: 60 },
				loggedByInitial: 'A'
			});
		});

		it('reports no yesterday events when the caller omits them', () => {
			const model = buildTodayViewModel(today(), [event()]);

			expect(model.yesterdayEvents).toEqual([]);
		});
	});

	it('passes the last diaper straight through', () => {
		const lastDiaper = { diaperType: 'poop' as const, at: '2026-07-30T11:00:00Z' };

		const model = buildTodayViewModel(today({ lastDiaper }), []);

		expect(model.lastDiaper).toEqual(lastDiaper);
	});

	describe('diaper counts', () => {
		function diaper(id: string, diaperType: DiaperType): EventResponse {
			return event({ id, type: 'diaper', detail: { kind: 'diaper', diaperType } });
		}

		it('tallies today only, ignoring yesterday', () => {
			const model = buildTodayViewModel(
				today(),
				[diaper('d1', 'pee')],
				[diaper('d2', 'pee'), diaper('d3', 'poop')]
			);

			expect(model.diaperCounts).toEqual({ total: 1, pee: 1, poop: 0, nothing: 0 });
		});

		it('counts `both` toward pee and poop alike, matching the backend rule', () => {
			const model = buildTodayViewModel(today(), [diaper('d1', 'both')]);

			expect(model.diaperCounts).toEqual({ total: 1, pee: 1, poop: 1, nothing: 0 });
		});

		it('counts an empty diaper as nothing, but still as a change', () => {
			const model = buildTodayViewModel(today(), [diaper('d1', 'nothing')]);

			expect(model.diaperCounts).toEqual({ total: 1, pee: 0, poop: 0, nothing: 1 });
		});

		it('ignores non-diaper events', () => {
			const model = buildTodayViewModel(today(), [event(), diaper('d1', 'poop')]);

			expect(model.diaperCounts).toEqual({ total: 1, pee: 0, poop: 1, nothing: 0 });
		});

		// The server still sends `diaperCounts`, but it is a UTC-day tally and the timeline above
		// the counter is a local-day one. Reading it would put "2 today" over three visible rows.
		it('ignores the UTC-day tally the server sends', () => {
			const model = buildTodayViewModel(
				today({ diaperCounts: { total: 9, pee: 9, poop: 9, nothing: 9 } }),
				[diaper('d1', 'pee')]
			);

			expect(model.diaperCounts).toEqual({ total: 1, pee: 1, poop: 0, nothing: 0 });
		});
	});
});

// The suite is pinned to Europe/Stockholm (vite.config.ts) — UTC+2 in July, UTC+1 in January. Both
// are exercised below; at UTC these tests would be vacuous.
describe('utcDatesForLocalDays', () => {
	it('covers a local day with the two UTC days it straddles', () => {
		// Local 2026-08-01 runs 2026-07-31T22:00Z → 2026-08-01T22:00Z.
		expect(utcDatesForLocalDays(new Date('2026-08-01T08:00:00+02:00'), 1).sort()).toEqual([
			'2026-07-31',
			'2026-08-01'
		]);
	});

	it('covers local today and yesterday in three fetches, not two', () => {
		expect(utcDatesForLocalDays(new Date('2026-08-01T08:00:00+02:00'), 2).sort()).toEqual([
			'2026-07-30',
			'2026-07-31',
			'2026-08-01'
		]);
	});

	it('reaches the same three dates from inside the small-hours window', () => {
		// 00:30 local is still 2026-07-31 in UTC — the case that used to label the whole of local
		// yesterday as "Today".
		expect(utcDatesForLocalDays(new Date('2026-08-01T00:30:00+02:00'), 2).sort()).toEqual([
			'2026-07-30',
			'2026-07-31',
			'2026-08-01'
		]);
	});

	it('rolls back across a month and year boundary', () => {
		expect(utcDatesForLocalDays(new Date('2027-01-01T12:00:00+01:00'), 2).sort()).toEqual([
			'2026-12-30',
			'2026-12-31',
			'2027-01-01'
		]);
	});

	it('spans the extra hour on a fall-back DST day', () => {
		// 2026-10-25 is 25 hours long in Stockholm (CEST → CET at 03:00 local).
		expect(utcDatesForLocalDays(new Date('2026-10-25T12:00:00+01:00'), 1).sort()).toEqual([
			'2026-10-24',
			'2026-10-25'
		]);
	});
});

describe('splitByLocalDay', () => {
	const now = new Date('2026-08-01T08:00:00+02:00');

	it('keeps a night feed on the local day it happened, not the UTC one', () => {
		// 01:00 local on Aug 1 is 23:00Z on Jul 31 — the bug this exists to fix.
		const { todayEvents, yesterdayEvents } = splitByLocalDay(
			[event({ id: 'night-feed', startTime: '2026-07-31T23:00:00Z' })],
			now
		);

		expect(todayEvents.map((e) => e.id)).toEqual(['night-feed']);
		expect(yesterdayEvents).toEqual([]);
	});

	it('keeps a late-evening event on the local day it happened', () => {
		// 23:30 local on Jul 31 is already 21:30Z the same day, so this one agrees with UTC.
		const { todayEvents, yesterdayEvents } = splitByLocalDay(
			[event({ id: 'evening', startTime: '2026-07-31T21:30:00Z' })],
			now
		);

		expect(todayEvents).toEqual([]);
		expect(yesterdayEvents.map((e) => e.id)).toEqual(['evening']);
	});

	it('orders each day newest first across the UTC pages it was pooled from', () => {
		// As fetched: three per-UTC-day responses concatenated, each sorted internally but not
		// with respect to the others. Local Aug 1 draws from two of them.
		const { todayEvents } = splitByLocalDay(
			[
				event({ id: 'noon', startTime: '2026-08-01T10:00:00Z' }),
				event({ id: 'breakfast', startTime: '2026-08-01T06:00:00Z' }),
				event({ id: 'night', startTime: '2026-07-31T23:00:00Z' })
			],
			now
		);

		expect(todayEvents.map((e) => e.id)).toEqual(['noon', 'breakfast', 'night']);
	});

	it('drops the over-fetched rows that fall outside both days', () => {
		const { todayEvents, yesterdayEvents } = splitByLocalDay(
			[event({ id: 'two-days-ago', startTime: '2026-07-30T10:00:00Z' })],
			now
		);

		expect(todayEvents).toEqual([]);
		expect(yesterdayEvents).toEqual([]);
	});

	it('splits on local midnight rather than on the UTC one', () => {
		const { todayEvents, yesterdayEvents } = splitByLocalDay(
			[
				// 23:59:59 local Jul 31.
				event({ id: 'just-before', startTime: '2026-07-31T21:59:59Z' }),
				// 00:00:00 local Aug 1.
				event({ id: 'just-after', startTime: '2026-07-31T22:00:00Z' })
			],
			now
		);

		expect(todayEvents.map((e) => e.id)).toEqual(['just-after']);
		expect(yesterdayEvents.map((e) => e.id)).toEqual(['just-before']);
	});
});

describe('toTodayScreenLayout', () => {
	function timelineEvent(id: string): TimelineEvent {
		return {
			id,
			at: '2026-07-31T12:05:00Z',
			endedAt: '2026-07-31T12:05:00Z',
			detail: { kind: 'bottle', amountMl: 90 },
			loggedByInitial: 'A'
		};
	}

	function model(overrides: Partial<TodayViewModel> = {}): TodayViewModel {
		return {
			awakeSince: null,
			activeBreastfeed: null,
			lastSleep: null,
			lastFeed: null,
			lastDiaper: null,
			diaperCounts: NO_DIAPERS,
			events: [],
			yesterdayEvents: [],
			...overrides
		};
	}

	const ACTIVE_BREASTFEED = {
		currentSide: 'left' as const,
		currentSideStartedAt: '2026-07-31T12:00:00Z',
		isPaused: false
	};

	it('renders both sections, today first, on an ordinary day', () => {
		const layout = toTodayScreenLayout(
			model({ events: [timelineEvent('t1')], yesterdayEvents: [timelineEvent('y1')] })
		);

		expect(layout.sections.map((s) => s.id)).toEqual(['today', 'yesterday']);
		expect(layout.showEmptyCard).toBe(false);
		expect(layout.showStats).toBe(true);
	});

	it('drops an empty yesterday rather than rendering a bare heading', () => {
		const layout = toTodayScreenLayout(model({ events: [timelineEvent('t1')] }));

		expect(layout.sections.map((s) => s.id)).toEqual(['today']);
	});

	// Just past midnight: today is empty, yesterday is full. The three flags disagree on purpose.
	it('keeps the stat row up on a quiet morning after a busy night', () => {
		const layout = toTodayScreenLayout(model({ yesterdayEvents: [timelineEvent('y1')] }));

		expect(layout.sections.map((s) => s.id)).toEqual(['yesterday']);
		// Today really is empty, so the card is right to speak up...
		expect(layout.showEmptyCard).toBe(true);
		// ...but last sleep/feed/diaper are unbounded, so the row still has something true to say.
		expect(layout.showStats).toBe(true);
	});

	it('shows nothing but the empty card for a brand-new baby', () => {
		const layout = toTodayScreenLayout(model());

		expect(layout.sections).toEqual([]);
		expect(layout.showEmptyCard).toBe(true);
		expect(layout.showStats).toBe(false);
	});

	it('lets a running breastfeed hold the stat row up with no logged event anywhere', () => {
		// The live session renders *in* the stat row, so it has to suppress the empty card too.
		const layout = toTodayScreenLayout(model({ activeBreastfeed: ACTIVE_BREASTFEED }));

		expect(layout.sections).toEqual([]);
		expect(layout.showEmptyCard).toBe(false);
		expect(layout.showStats).toBe(true);
	});

	// `awakeSince` has its own hero card, so the empty card would be a contradiction — but it is
	// not a stat, so it does not raise the stat row.
	it('suppresses the empty card while awake, without raising the stat row', () => {
		const layout = toTodayScreenLayout(model({ awakeSince: '2026-07-31T09:00:00Z' }));

		expect(layout.showEmptyCard).toBe(false);
		expect(layout.showStats).toBe(false);
	});
});
