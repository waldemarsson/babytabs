import { describe, expect, it } from 'vitest';
import type { EventResponse, TodayResponse, VitaminDSummary } from '$lib/events';
import {
	buildDailyTotals,
	buildTodayViewModel,
	isVitaminDLate,
	missedVitaminDYesterday,
	toTodayScreenLayout,
	VITAMIN_D_WARNING_HOUR,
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
		vitaminD: null,
		...overrides
	};
}

function vitaminDSummary(overrides: Partial<VitaminDSummary> = {}): VitaminDSummary {
	return {
		eventId: 'v1',
		at: '2026-07-30T08:00:00Z',
		loggedByName: 'Ada',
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

	// AC12: `awakeSince` used to be permanently null, so the Sleep tile's awake state never
	// rendered. It is derived from the same completed-sleep resolution as `lastSleep` above.
	describe('awakeSince', () => {
		it("is the last completed sleep's end time", () => {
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

			expect(model.awakeSince).toBe('2026-07-30T14:30:00Z');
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

			expect(model.awakeSince).toBe('2026-07-30T13:00:00Z');
		});

		it('is null while a sleep session is still running', () => {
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

			expect(model.awakeSince).toBeNull();
		});

		it('is null when there is no sleep history at all', () => {
			const model = buildTodayViewModel(today(), []);

			expect(model.awakeSince).toBeNull();
		});
	});

	describe('vitamin D', () => {
		it('passes through a taken dose', () => {
			const dose = vitaminDSummary();

			const model = buildTodayViewModel(today({ vitaminD: dose }), []);

			expect(model.vitaminD).toEqual(dose);
		});

		it('reports null when nothing has been logged for the requested date', () => {
			const model = buildTodayViewModel(today({ vitaminD: null }), []);

			expect(model.vitaminD).toBeNull();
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

		it('carries a vitamin D dose through to the timeline', () => {
			const model = buildTodayViewModel(today(), [
				event({ type: 'vitaminD', detail: { kind: 'vitaminD', drops: 5 } })
			]);

			expect(model.events[0]!.detail).toEqual({ kind: 'vitaminD', drops: 5 });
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

	// The server's tally and the today timeline now resolve the same Stockholm day
	// (`AppTimeZone.DayRange`), so the counter is taken from `/today` rather than recounted from
	// the rows. A client-side recount would be a second, drifting implementation of the backend's
	// `both`-counts-as-pee-and-poop rule.
	describe('diaper counts', () => {
		function diaper(id: string, diaperType: DiaperType): EventResponse {
			return event({ id, type: 'diaper', detail: { kind: 'diaper', diaperType } });
		}

		it("takes the server's tally verbatim", () => {
			const counts = { total: 3, pee: 2, poop: 2, nothing: 1 };

			const model = buildTodayViewModel(today({ diaperCounts: counts }), [diaper('d1', 'pee')]);

			expect(model.diaperCounts).toEqual(counts);
		});

		it('does not recount from the timeline rows', () => {
			const model = buildTodayViewModel(today(), [
				diaper('d1', 'pee'),
				diaper('d2', 'both'),
				diaper('d3', 'nothing')
			]);

			expect(model.diaperCounts).toEqual(NO_DIAPERS);
		});
	});

	describe('timeline sections', () => {
		it('keeps each section in the order the server returned it', () => {
			const model = buildTodayViewModel(
				today(),
				[event({ id: 'noon' }), event({ id: 'breakfast' })],
				[event({ id: 'evening' }), event({ id: 'lunch' })]
			);

			expect(model.events.map((e) => e.id)).toEqual(['noon', 'breakfast']);
			expect(model.yesterdayEvents.map((e) => e.id)).toEqual(['evening', 'lunch']);
		});

		it('never moves a row between sections, whatever its timestamp', () => {
			// The two lists are two `/events?date=` responses; the backend already decided which
			// Stockholm day each row belongs to. A late-evening instant stays where it was put.
			const model = buildTodayViewModel(
				today(),
				[event({ id: 'night-feed', startTime: '2026-07-31T23:00:00Z' })],
				[event({ id: 'evening', startTime: '2026-07-31T21:30:00Z' })]
			);

			expect(model.events.map((e) => e.id)).toEqual(['night-feed']);
			expect(model.yesterdayEvents.map((e) => e.id)).toEqual(['evening']);
		});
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
			vitaminD: null,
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

describe('buildDailyTotals', () => {
	const NOW = new Date('2026-07-31T15:00:00Z');

	function timelineEvent(overrides: Partial<TimelineEvent> = {}): TimelineEvent {
		return {
			id: 'e1',
			at: '2026-07-31T12:05:00Z',
			endedAt: '2026-07-31T12:05:00Z',
			detail: { kind: 'bottle', amountMl: 90 },
			loggedByInitial: 'A',
			...overrides
		};
	}

	function sleep(minutes: number, overrides: Partial<TimelineEvent> = {}): TimelineEvent {
		return timelineEvent({ detail: { kind: 'sleep', durationMinutes: minutes }, ...overrides });
	}

	function breastfeed(leftMinutes: number, rightMinutes: number): TimelineEvent {
		return timelineEvent({
			detail: {
				kind: 'breastfeed',
				durationMinutes: leftMinutes + rightMinutes,
				leftMinutes,
				rightMinutes
			}
		});
	}

	it('reports zeroes for a day with nothing logged', () => {
		expect(buildDailyTotals([], NOW)).toEqual({
			sleepMinutes: 0,
			sleepCount: 0,
			breastfeedMinutes: 0,
			bottleMl: 0,
			feedCount: 0
		});
	});

	it('sums finished sleeps and counts the naps', () => {
		const totals = buildDailyTotals([sleep(90), sleep(45), sleep(30)], NOW);

		expect(totals.sleepMinutes).toBe(165);
		expect(totals.sleepCount).toBe(3);
	});

	// The chosen behaviour: the total ticks up during a nap rather than reading stale for two hours.
	it('counts a running sleep’s elapsed time so far, not its served duration', () => {
		const running = sleep(0, { at: '2026-07-31T14:30:00Z', endedAt: null });

		const totals = buildDailyTotals([sleep(60), running], NOW);

		expect(totals.sleepMinutes).toBe(90);
		expect(totals.sleepCount).toBe(2);
	});

	// Guards against a clock skew between device and server rendering a negative total.
	it('floors a running sleep that appears to start in the future at zero', () => {
		const totals = buildDailyTotals([sleep(0, { at: '2026-07-31T15:10:00Z', endedAt: null })], NOW);

		expect(totals.sleepMinutes).toBe(0);
	});

	// Unlike sleep, this stays on the served value — it already excludes paused time, which
	// recomputing from `at` would silently count.
	it('keeps a running breastfeed’s served duration rather than recomputing it', () => {
		const running = timelineEvent({
			at: '2026-07-31T14:00:00Z',
			endedAt: null,
			detail: { kind: 'breastfeed', durationMinutes: 12, leftMinutes: 12, rightMinutes: 0 }
		});

		const totals = buildDailyTotals([running], NOW);

		expect(totals.breastfeedMinutes).toBe(12);
		expect(totals.feedCount).toBe(1);
	});

	it('keeps breast minutes and bottle millilitres apart while counting both as feeds', () => {
		const totals = buildDailyTotals(
			[
				breastfeed(10, 8),
				timelineEvent({ detail: { kind: 'bottle', amountMl: 90 } }),
				breastfeed(5, 0)
			],
			NOW
		);

		expect(totals).toMatchObject({ breastfeedMinutes: 23, bottleMl: 90, feedCount: 3 });
	});

	it('ignores diaper and vitamin D rows, which are summarised from elsewhere', () => {
		const totals = buildDailyTotals(
			[
				timelineEvent({ detail: { kind: 'diaper', diaperType: 'both' } }),
				timelineEvent({ detail: { kind: 'vitaminD', drops: 5 } })
			],
			NOW
		);

		expect(totals.feedCount).toBe(0);
		expect(totals.sleepCount).toBe(0);
	});
});

describe('isVitaminDLate', () => {
	it('is false at 13:59 Stockholm and true at 14:00, off VITAMIN_D_WARNING_HOUR', () => {
		expect(VITAMIN_D_WARNING_HOUR).toBe(14);
		// 11:59/12:00 UTC in July is 13:59/14:00 Stockholm (CEST, +2).
		expect(isVitaminDLate(null, new Date('2026-07-15T11:59:00Z'), true)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), true)).toBe(true);
	});

	it('is false once the dose is taken, even late at night', () => {
		expect(isVitaminDLate(vitaminDSummary(), new Date('2026-07-15T21:59:00Z'), true)).toBe(false);
	});

	it('is false in the morning either way', () => {
		// 06:00 UTC is 08:00 Stockholm.
		expect(isVitaminDLate(null, new Date('2026-07-15T06:00:00Z'), true)).toBe(false);
		expect(isVitaminDLate(vitaminDSummary(), new Date('2026-07-15T06:00:00Z'), true)).toBe(false);
	});

	it('stays true when 14:00 Stockholm falls in the small hours of the next Auckland date', () => {
		// 12:00 UTC = 14:00 Stockholm (CEST) = 00:00 the next day in Auckland (NZST, +12) — a
		// device-zone leak would read this as an early, not-yet-late hour.
		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), true)).toBe(true);
	});

	it('stays false when 14:00 Auckland is only the small hours in Stockholm', () => {
		// 14:00 NZST on the 15th is 02:00 UTC, which is 04:00 Stockholm (CEST).
		expect(isVitaminDLate(null, new Date('2026-07-15T02:00:00Z'), true)).toBe(false);
	});

	it('is correct at the boundary on both DST transition days', () => {
		// 2026-03-28 (CET, +1): 14:00 Stockholm is 13:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-03-28T12:59:00Z'), true)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-03-28T13:00:00Z'), true)).toBe(true);
		// 2026-03-29 (already CEST, +2, by noon): 14:00 Stockholm is 12:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-03-29T11:59:00Z'), true)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-03-29T12:00:00Z'), true)).toBe(true);
		// 2026-10-24 (still CEST, +2): 14:00 Stockholm is 12:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-10-24T11:59:00Z'), true)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-10-24T12:00:00Z'), true)).toBe(true);
		// 2026-10-25 (back on CET, +1, by noon): 14:00 Stockholm is 13:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-10-25T12:59:00Z'), true)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-10-25T13:00:00Z'), true)).toBe(true);
	});

	it('is false before the first fetch lands, however late the hour', () => {
		// The route renders its placeholder view-model (`vitaminD: null`) while `/today` is still in
		// flight; without the `loaded` gate every cold start after 14:00 opened on the warning.
		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), false)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-07-15T21:59:00Z'), false)).toBe(false);
	});
});

describe('missedVitaminDYesterday', () => {
	function timelineEvent(overrides: Partial<TimelineEvent> = {}): TimelineEvent {
		return {
			id: 'y1',
			at: '2026-07-30T20:00:00Z',
			endedAt: '2026-07-30T20:00:00Z',
			detail: { kind: 'bottle', amountMl: 90 },
			loggedByInitial: 'A',
			...overrides
		};
	}

	it('is true for a non-empty yesterday with no vitamin D entry', () => {
		expect(missedVitaminDYesterday(null, [timelineEvent()])).toBe(true);
	});

	it('is false when yesterday holds a vitamin D entry', () => {
		const events = [
			timelineEvent(),
			timelineEvent({ id: 'y2', detail: { kind: 'vitaminD', drops: 5 } })
		];

		expect(missedVitaminDYesterday(null, events)).toBe(false);
	});

	it('is false when yesterday is empty — the first-day-of-use guard', () => {
		expect(missedVitaminDYesterday(null, [])).toBe(false);
	});

	it('is false whenever today’s dose is taken, regardless of yesterday', () => {
		expect(missedVitaminDYesterday(vitaminDSummary(), [timelineEvent()])).toBe(false);
		expect(missedVitaminDYesterday(vitaminDSummary(), [])).toBe(false);
	});
});
