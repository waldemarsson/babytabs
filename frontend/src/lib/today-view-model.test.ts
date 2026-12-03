import { describe, expect, it } from 'vitest';
import type { EventResponse, TodayResponse, VitaminDSummary } from '#lib/events.js';
import type { HouseholdPreferences } from '#lib/households.js';
import {
	buildDailyTotals,
	buildTodayViewModel,
	enabledTileKinds,
	groupTimelineEvents,
	partialDayMinutes,
	isVitaminDLate,
	missedVitaminDYesterday,
	summaryRowKinds,
	toTodayScreenLayout,
	type DailyTotals,
	type TodayViewModel
} from '#lib/today-view-model.js';
import type { DiaperType, TimelineEvent } from '#lib/types.js';

const NO_DIAPERS = { total: 0, pee: 0, poop: 0, empty: 0 };

/** 12:30 Stockholm on 2026-07-30 — the instant the fixtures' two timeline lists were requested. */
const FETCHED_AT = new Date('2026-07-30T10:30:00Z');
const FETCHED_AT_ISO = FETCHED_AT.toISOString();
const YESTERDAY = '2026-07-30';

/** A household that tracks everything and warns at the historical 14:00 — the baseline the
 *  pre-preferences assertions were written against, so they keep meaning what they meant. */
function prefs(overrides: Partial<HouseholdPreferences> = {}): HouseholdPreferences {
	return {
		trackSleep: true,
		trackFeed: true,
		trackDiaper: true,
		trackVitaminD: true,
		trackDevelopment: true,
		vitaminDWarningEnabled: true,
		vitaminDWarningHour: 14,
		...overrides
	};
}

const PREFS = prefs();

const NOTHING_RUNNING = { sleep: false, feed: false };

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
		type: 'bottle',
		startTime: '2026-07-30T12:05:00Z',
		endTime: '2026-07-30T12:05:00Z',
		notes: null,
		detail: { kind: 'bottle', amountMl: 90 },
		loggedByName: 'Ada',
		dayMinutes: null,
		...overrides
	};
}

describe('buildTodayViewModel', () => {
	it('reports a genuinely empty day as empty', () => {
		const model = buildTodayViewModel(today(), [], [], FETCHED_AT);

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
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
			);

			expect(model.awakeSince).toBeNull();
		});

		it('is null when there is no sleep history at all', () => {
			const model = buildTodayViewModel(today(), [], [], FETCHED_AT);

			expect(model.awakeSince).toBeNull();
		});
	});

	describe('vitamin D', () => {
		it('passes through a taken dose', () => {
			const dose = vitaminDSummary();

			const model = buildTodayViewModel(today({ vitaminD: dose }), [], [], FETCHED_AT);

			expect(model.vitaminD).toEqual(dose);
		});

		it('reports null when nothing has been logged for the requested date', () => {
			const model = buildTodayViewModel(today({ vitaminD: null }), [], [], FETCHED_AT);

			expect(model.vitaminD).toBeNull();
		});
	});

	describe('last feed', () => {
		it('reports a bottle', () => {
			const model = buildTodayViewModel(
				today({ lastFeed: { kind: 'bottle', at: '2026-07-30T12:05:00Z', amountMl: 90 } }),
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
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
				[],
				[],
				FETCHED_AT
			);

			expect(model.activeBreastfeed).toBeNull();
		});
	});

	describe('timeline events', () => {
		it('maps an event onto the timeline shape', () => {
			const model = buildTodayViewModel(today(), [event()], [], FETCHED_AT);

			expect(model.events).toEqual([
				{
					id: 'e1',
					at: '2026-07-30T12:05:00Z',
					endedAt: '2026-07-30T12:05:00Z',
					detail: { kind: 'bottle', amountMl: 90 },
					loggedByInitial: 'A',
					dayMinutes: null
				}
			]);
		});

		it('carries each copy’s own day minutes when a session is listed on both days', () => {
			const overnight = {
				id: 'night',
				type: 'sleep' as const,
				startTime: '2026-07-29T20:00:00Z',
				endTime: '2026-07-30T04:00:00Z',
				detail: { kind: 'sleep' as const, durationMinutes: 480, isActive: false }
			};

			const model = buildTodayViewModel(
				today(),
				[event({ ...overnight, dayMinutes: 360 })],
				[event({ ...overnight, dayMinutes: 120 })],
				FETCHED_AT
			);

			expect(model.events[0]).toMatchObject({ id: 'night', dayMinutes: 360 });
			expect(model.yesterdayEvents[0]).toMatchObject({ id: 'night', dayMinutes: 120 });
		});

		it('stamps the fetch instant and resolves both section dates from it in Stockholm', () => {
			// 00:30 Stockholm on 07-31, while UTC still reads 07-30.
			const fetchedAt = new Date('2026-07-30T22:30:00Z');

			const model = buildTodayViewModel(today(), [], [], fetchedAt);

			expect(model).toMatchObject({
				fetchedAt: '2026-07-30T22:30:00.000Z',
				todayDate: '2026-07-31',
				yesterdayDate: '2026-07-30'
			});
		});

		it('drops the end time of a still-running event', () => {
			const model = buildTodayViewModel(
				today(),
				[
					event({
						type: 'sleep',
						endTime: '2026-07-30T14:00:00Z',
						detail: { kind: 'sleep', durationMinutes: 60, isActive: true }
					})
				],
				[],
				FETCHED_AT
			);

			expect(model.events[0]!.endedAt).toBeNull();
		});

		it('keeps the end time of a finished event', () => {
			const model = buildTodayViewModel(
				today(),
				[
					event({
						type: 'sleep',
						endTime: '2026-07-30T14:00:00Z',
						detail: { kind: 'sleep', durationMinutes: 60, isActive: false }
					})
				],
				[],
				FETCHED_AT
			);

			expect(model.events[0]!.endedAt).toBe('2026-07-30T14:00:00Z');
		});

		// The timeline's own detail mapping, distinct from the lastFeed path above: a field
		// transposed here renders as "18 min · L0/R0" with nothing else failing.
		it('carries every minute field of a breastfeed through to the timeline', () => {
			const model = buildTodayViewModel(
				today(),
				[
					event({
						type: 'breast',
						endTime: '2026-07-30T12:23:00Z',
						detail: {
							kind: 'breastfeed',
							durationMinutes: 18,
							leftMinutes: 10,
							rightMinutes: 8,
							isActive: false,
							segments: []
						}
					})
				],
				[],
				FETCHED_AT
			);

			expect(model.events[0]!.detail).toEqual({
				kind: 'breastfeed',
				durationMinutes: 18,
				leftMinutes: 10,
				rightMinutes: 8
			});
		});

		it('carries a diaper type through to the timeline', () => {
			const model = buildTodayViewModel(
				today(),
				[event({ type: 'diaper', detail: { kind: 'diaper', diaperType: 'both', size: 'large' } })],
				[],
				FETCHED_AT
			);

			expect(model.events[0]!.detail).toEqual({
				kind: 'diaper',
				diaperType: 'both',
				size: 'large'
			});
		});

		it('carries a vitamin D dose through to the timeline', () => {
			const model = buildTodayViewModel(
				today(),
				[event({ type: 'vitaminD', detail: { kind: 'vitaminD', drops: 5 } })],
				[],
				FETCHED_AT
			);

			expect(model.events[0]!.detail).toEqual({ kind: 'vitaminD', drops: 5 });
		});

		it('carries a sleep duration through to the timeline', () => {
			const model = buildTodayViewModel(
				today(),
				[
					event({
						type: 'sleep',
						endTime: '2026-07-30T13:05:00Z',
						detail: { kind: 'sleep', durationMinutes: 60, isActive: false }
					})
				],
				[],
				FETCHED_AT
			);

			expect(model.events[0]!.detail).toEqual({ kind: 'sleep', durationMinutes: 60 });
		});

		it('uppercases the logger initial', () => {
			const model = buildTodayViewModel(today(), [event({ loggedByName: 'ada' })], [], FETCHED_AT);

			expect(model.events[0]!.loggedByInitial).toBe('A');
		});

		it.each([
			['a missing name', null],
			['an empty name', '']
		])('falls back to "?" for %s', (_label, loggedByName) => {
			const model = buildTodayViewModel(today(), [event({ loggedByName })], [], FETCHED_AT);

			expect(model.events[0]!.loggedByInitial).toBe('?');
		});

		it('keeps yesterday in its own section rather than merging it into today', () => {
			const model = buildTodayViewModel(
				today(),
				[event({ id: 'today-1' })],
				[event({ id: 'yesterday-1', startTime: '2026-07-29T22:00:00Z' })],
				FETCHED_AT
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
				],
				FETCHED_AT
			);

			expect(model.yesterdayEvents[0]).toMatchObject({
				endedAt: null,
				detail: { kind: 'sleep', durationMinutes: 60 },
				loggedByInitial: 'A'
			});
		});

		it('reports no yesterday events when the caller omits them', () => {
			const model = buildTodayViewModel(today(), [event()], [], FETCHED_AT);

			expect(model.yesterdayEvents).toEqual([]);
		});
	});

	it('passes the last diaper straight through', () => {
		const lastDiaper = {
			diaperType: 'poop' as const,
			size: 'small' as const,
			at: '2026-07-30T11:00:00Z'
		};

		const model = buildTodayViewModel(today({ lastDiaper }), [], [], FETCHED_AT);

		expect(model.lastDiaper).toEqual(lastDiaper);
	});

	// The server's tally and the today timeline now resolve the same Stockholm day
	// (`AppTimeZone.DayRange`), so the counter is taken from `/today` rather than recounted from
	// the rows. A client-side recount would be a second, drifting implementation of the backend's
	// `both`-counts-as-pee-and-poop rule.
	describe('diaper counts', () => {
		function diaper(id: string, diaperType: DiaperType): EventResponse {
			return event({
				id,
				type: 'diaper',
				detail: { kind: 'diaper', diaperType, size: diaperType === 'empty' ? null : 'small' }
			});
		}

		it("takes the server's tally verbatim", () => {
			const counts = { total: 3, pee: 2, poop: 2, empty: 1 };

			const model = buildTodayViewModel(
				today({ diaperCounts: counts }),
				[diaper('d1', 'pee')],
				[],
				FETCHED_AT
			);

			expect(model.diaperCounts).toEqual(counts);
		});

		it('does not recount from the timeline rows', () => {
			const model = buildTodayViewModel(
				today(),
				[diaper('d1', 'pee'), diaper('d2', 'both'), diaper('d3', 'empty')],
				[],
				FETCHED_AT
			);

			expect(model.diaperCounts).toEqual(NO_DIAPERS);
		});
	});

	describe('timeline sections', () => {
		it('keeps each section in the order the server returned it', () => {
			const model = buildTodayViewModel(
				today(),
				[event({ id: 'noon' }), event({ id: 'breakfast' })],
				[event({ id: 'evening' }), event({ id: 'lunch' })],
				FETCHED_AT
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
				[event({ id: 'evening', startTime: '2026-07-31T21:30:00Z' })],
				FETCHED_AT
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
			loggedByInitial: 'A',
			dayMinutes: null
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
			fetchedAt: FETCHED_AT_ISO,
			todayDate: '2026-07-31',
			yesterdayDate: YESTERDAY,
			...overrides
		};
	}

	const ACTIVE_BREASTFEED = {
		currentSide: 'left' as const,
		currentSideStartedAt: '2026-07-31T12:00:00Z',
		isPaused: false
	};

	it('stamps each section with the date it was fetched for', () => {
		const layout = toTodayScreenLayout(
			model({ events: [timelineEvent('t1')], yesterdayEvents: [timelineEvent('y1')] })
		);

		expect(layout.sections.map(({ id, date }) => [id, date])).toEqual([
			['today', '2026-07-31'],
			['yesterday', YESTERDAY]
		]);
	});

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
	/** Ten minutes before `NOW` — when the lists the rows came from were requested. */
	const FETCHED = '2026-07-31T14:50:00Z';

	function timelineEvent(overrides: Partial<TimelineEvent> = {}): TimelineEvent {
		return {
			id: 'e1',
			at: '2026-07-31T12:05:00Z',
			endedAt: '2026-07-31T12:05:00Z',
			detail: { kind: 'bottle', amountMl: 90 },
			loggedByInitial: 'A',
			dayMinutes: null,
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
		expect(buildDailyTotals([], NOW, FETCHED)).toEqual({
			sleepMinutes: 0,
			sleepCount: 0,
			breastfeedMinutes: 0,
			bottleMl: 0,
			feedCount: 0
		});
	});

	it('sums finished sleeps and counts the naps', () => {
		const totals = buildDailyTotals([sleep(90), sleep(45), sleep(30)], NOW, FETCHED);

		expect(totals.sleepMinutes).toBe(165);
		expect(totals.sleepCount).toBe(3);
	});

	// The chosen behaviour: the total ticks up during a nap rather than reading stale for two hours.
	it('ticks a running sleep forward from its served day minutes by the time since the fetch', () => {
		const running = sleep(20, { at: '2026-07-31T14:30:00Z', endedAt: null, dayMinutes: 20 });

		const totals = buildDailyTotals([sleep(60, { dayMinutes: 60 }), running], NOW, FETCHED);

		expect(totals.sleepMinutes).toBe(90);
		expect(totals.sleepCount).toBe(2);
	});

	// 22:00 yesterday to now: the served 197 minutes are today's share as of the fetch, and only the
	// ten minutes since are added — never the two hours before midnight.
	it('adds only today’s minutes for a running sleep that started yesterday', () => {
		const overnight = sleep(317, {
			at: '2026-07-30T20:00:00Z',
			endedAt: null,
			dayMinutes: 197
		});

		const totals = buildDailyTotals([overnight], NOW, FETCHED);

		expect(totals.sleepMinutes).toBe(207);
		expect(totals.sleepCount).toBe(1);
	});

	it('counts a finished overnight sleep’s share of this day once, not its full duration', () => {
		const overnight = sleep(480, {
			at: '2026-07-30T20:00:00Z',
			endedAt: '2026-07-31T04:00:00Z',
			dayMinutes: 360
		});

		const totals = buildDailyTotals([overnight, sleep(45, { dayMinutes: 45 })], NOW, FETCHED);

		expect(totals.sleepMinutes).toBe(405);
		expect(totals.sleepCount).toBe(2);
	});

	// Guards against a clock skew between the fetch stamp and the tick rendering a shrinking total.
	it('never subtracts time when the fetch stamp is ahead of now', () => {
		const totals = buildDailyTotals(
			[sleep(15, { at: '2026-07-31T14:30:00Z', endedAt: null, dayMinutes: 15 })],
			NOW,
			'2026-07-31T15:10:00Z'
		);

		expect(totals.sleepMinutes).toBe(15);
	});

	it('falls back to the served duration for a row without day minutes', () => {
		const totals = buildDailyTotals([sleep(30), breastfeed(10, 5)], NOW, FETCHED);

		expect(totals).toMatchObject({ sleepMinutes: 30, breastfeedMinutes: 15 });
	});

	it('sums each breastfeed’s day minutes and counts it as a feed even at zero', () => {
		const acrossMidnight = timelineEvent({
			detail: { kind: 'breastfeed', durationMinutes: 25, leftMinutes: 15, rightMinutes: 10 },
			dayMinutes: 15
		});
		// Paused across midnight: listed on this day, with nothing of it inside the day.
		const pausedOver = timelineEvent({
			id: 'e2',
			endedAt: null,
			detail: { kind: 'breastfeed', durationMinutes: 20, leftMinutes: 20, rightMinutes: 0 },
			dayMinutes: 0
		});

		const totals = buildDailyTotals([acrossMidnight, pausedOver], NOW, FETCHED);

		expect(totals).toMatchObject({ breastfeedMinutes: 15, feedCount: 2 });
	});

	// Unlike sleep, this stays on the served value — it already excludes paused time, which
	// ticking it forward would silently count a pause in progress.
	it('keeps a running breastfeed’s served duration rather than recomputing it', () => {
		const running = timelineEvent({
			at: '2026-07-31T14:00:00Z',
			endedAt: null,
			detail: { kind: 'breastfeed', durationMinutes: 12, leftMinutes: 12, rightMinutes: 0 },
			dayMinutes: 12
		});

		const totals = buildDailyTotals([running], NOW, FETCHED);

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
			NOW,
			FETCHED
		);

		expect(totals).toMatchObject({ breastfeedMinutes: 23, bottleMl: 90, feedCount: 3 });
	});

	it('ignores diaper and vitamin D rows, which are summarised from elsewhere', () => {
		const totals = buildDailyTotals(
			[
				timelineEvent({ detail: { kind: 'diaper', diaperType: 'both', size: 'small' } }),
				timelineEvent({ detail: { kind: 'vitaminD', drops: 5 } })
			],
			NOW,
			FETCHED
		);

		expect(totals.feedCount).toBe(0);
		expect(totals.sleepCount).toBe(0);
	});
});

describe('isVitaminDLate', () => {
	it('is false at 13:59 Stockholm and true at 14:00, the default warning hour', () => {
		// 11:59/12:00 UTC in July is 13:59/14:00 Stockholm (CEST, +2).
		expect(isVitaminDLate(null, new Date('2026-07-15T11:59:00Z'), true, PREFS)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), true, PREFS)).toBe(true);
	});

	it('is false once the dose is taken, even late at night', () => {
		expect(isVitaminDLate(vitaminDSummary(), new Date('2026-07-15T21:59:00Z'), true, PREFS)).toBe(
			false
		);
	});

	it('is false in the morning either way', () => {
		// 06:00 UTC is 08:00 Stockholm.
		expect(isVitaminDLate(null, new Date('2026-07-15T06:00:00Z'), true, PREFS)).toBe(false);
		expect(isVitaminDLate(vitaminDSummary(), new Date('2026-07-15T06:00:00Z'), true, PREFS)).toBe(
			false
		);
	});

	it('stays true when 14:00 Stockholm falls in the small hours of the next Auckland date', () => {
		// 12:00 UTC = 14:00 Stockholm (CEST) = 00:00 the next day in Auckland (NZST, +12) — a
		// device-zone leak would read this as an early, not-yet-late hour.
		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), true, PREFS)).toBe(true);
	});

	it('stays false when 14:00 Auckland is only the small hours in Stockholm', () => {
		// 14:00 NZST on the 15th is 02:00 UTC, which is 04:00 Stockholm (CEST).
		expect(isVitaminDLate(null, new Date('2026-07-15T02:00:00Z'), true, PREFS)).toBe(false);
	});

	it('is correct at the boundary on both DST transition days', () => {
		// 2026-03-28 (CET, +1): 14:00 Stockholm is 13:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-03-28T12:59:00Z'), true, PREFS)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-03-28T13:00:00Z'), true, PREFS)).toBe(true);
		// 2026-03-29 (already CEST, +2, by noon): 14:00 Stockholm is 12:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-03-29T11:59:00Z'), true, PREFS)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-03-29T12:00:00Z'), true, PREFS)).toBe(true);
		// 2026-10-24 (still CEST, +2): 14:00 Stockholm is 12:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-10-24T11:59:00Z'), true, PREFS)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-10-24T12:00:00Z'), true, PREFS)).toBe(true);
		// 2026-10-25 (back on CET, +1, by noon): 14:00 Stockholm is 13:00 UTC.
		expect(isVitaminDLate(null, new Date('2026-10-25T12:59:00Z'), true, PREFS)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-10-25T13:00:00Z'), true, PREFS)).toBe(true);
	});

	it('is false before the first fetch lands, however late the hour', () => {
		// The route renders its placeholder view-model (`vitaminD: null`) while `/today` is still in
		// flight; without the `loaded` gate every cold start after 14:00 opened on the warning.
		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), false, PREFS)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-07-15T21:59:00Z'), false, PREFS)).toBe(false);
	});

	it('takes its boundary from the household’s configured hour, not the old constant', () => {
		// 18:00 Stockholm (CEST) is 16:00 UTC. At 14:00 — late under the old fixed threshold — a
		// household that doses in the evening is not late at all.
		const evening = prefs({ vitaminDWarningHour: 18 });

		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), true, evening)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-07-15T15:59:00Z'), true, evening)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-07-15T16:00:00Z'), true, evening)).toBe(true);
	});

	it('warns all day at hour 0, and not at all when the switch is off', () => {
		// 22:00 UTC on the 14th is already 00:00 Stockholm on the 15th.
		expect(
			isVitaminDLate(
				null,
				new Date('2026-07-14T22:00:00Z'),
				true,
				prefs({ vitaminDWarningHour: 0 })
			)
		).toBe(true);
		expect(
			isVitaminDLate(
				null,
				new Date('2026-07-15T21:00:00Z'),
				true,
				prefs({ vitaminDWarningEnabled: false })
			)
		).toBe(false);
	});

	it('is false when the household does not track vitamin D, switch notwithstanding', () => {
		const untracked = prefs({ trackVitaminD: false, vitaminDWarningEnabled: true });

		expect(isVitaminDLate(null, new Date('2026-07-15T21:00:00Z'), true, untracked)).toBe(false);
	});

	it('is false before preferences load, at any hour', () => {
		// Otherwise the tile would warn at the old 14:00 default and then re-decide once the real
		// hour arrived — a flash of a warning the household may have configured away entirely.
		expect(isVitaminDLate(null, new Date('2026-07-15T12:00:00Z'), true, null)).toBe(false);
		expect(isVitaminDLate(null, new Date('2026-07-15T21:59:00Z'), true, null)).toBe(false);
	});
});

describe('enabledTileKinds', () => {
	it('renders all four when everything is tracked', () => {
		expect(enabledTileKinds(PREFS, NOTHING_RUNNING)).toEqual([
			'sleep',
			'feed',
			'diaper',
			'vitaminD'
		]);
	});

	it('drops exactly the untracked kinds, keeping the fixed order', () => {
		expect(enabledTileKinds(prefs({ trackFeed: false }), NOTHING_RUNNING)).toEqual([
			'sleep',
			'diaper',
			'vitaminD'
		]);
		expect(
			enabledTileKinds(prefs({ trackSleep: false, trackVitaminD: false }), NOTHING_RUNNING)
		).toEqual(['feed', 'diaper']);
	});

	it('returns nothing when the household tracks nothing', () => {
		const none = prefs({
			trackSleep: false,
			trackFeed: false,
			trackDiaper: false,
			trackVitaminD: false
		});

		expect(enabledTileKinds(none, NOTHING_RUNNING)).toEqual([]);
	});

	it('keeps a running session’s tile even when its kind is switched off', () => {
		// The tile is the stop control. Hiding it mid-session leaves a timer counting up with no
		// visible way to end it — the one case where the toggle must not win.
		expect(enabledTileKinds(prefs({ trackSleep: false }), { sleep: true, feed: false })).toEqual([
			'sleep',
			'feed',
			'diaper',
			'vitaminD'
		]);
		expect(enabledTileKinds(prefs({ trackFeed: false }), { sleep: false, feed: true })).toEqual([
			'sleep',
			'feed',
			'diaper',
			'vitaminD'
		]);
	});

	it('drops the tile once the session it was protecting ends', () => {
		const noSleep = prefs({ trackSleep: false });

		expect(enabledTileKinds(noSleep, { sleep: true, feed: false })).toContain('sleep');
		expect(enabledTileKinds(noSleep, NOTHING_RUNNING)).not.toContain('sleep');
	});

	it('renders all four before preferences load', () => {
		expect(enabledTileKinds(null, NOTHING_RUNNING)).toEqual([
			'sleep',
			'feed',
			'diaper',
			'vitaminD'
		]);
	});
});

describe('summaryRowKinds', () => {
	function totals(overrides: Partial<DailyTotals> = {}): DailyTotals {
		return {
			sleepMinutes: 180,
			sleepCount: 2,
			breastfeedMinutes: 20,
			bottleMl: 90,
			feedCount: 3,
			...overrides
		};
	}

	const SOME_DIAPERS = { total: 4, pee: 2, poop: 1, empty: 1 };

	it('returns a row per tracked kind that has something logged today', () => {
		expect(summaryRowKinds(totals(), SOME_DIAPERS, PREFS)).toEqual(['sleep', 'feed', 'diapers']);
	});

	it('omits an untracked kind even when it has totals', () => {
		expect(summaryRowKinds(totals(), SOME_DIAPERS, prefs({ trackDiaper: false }))).toEqual([
			'sleep',
			'feed'
		]);
		expect(summaryRowKinds(totals(), SOME_DIAPERS, prefs({ trackSleep: false }))).toEqual([
			'feed',
			'diapers'
		]);
	});

	it('omits a tracked kind with nothing logged, as before', () => {
		expect(summaryRowKinds(totals({ sleepCount: 0 }), SOME_DIAPERS, PREFS)).toEqual([
			'feed',
			'diapers'
		]);
		expect(summaryRowKinds(totals(), NO_DIAPERS, PREFS)).toEqual(['sleep', 'feed']);
	});

	it('returns nothing when the household tracks nothing — which drops the card entirely', () => {
		const none = prefs({
			trackSleep: false,
			trackFeed: false,
			trackDiaper: false,
			trackVitaminD: false
		});

		expect(summaryRowKinds(totals(), SOME_DIAPERS, none)).toEqual([]);
	});

	it('makes no running-session exception — a tally strands nobody', () => {
		expect(summaryRowKinds(totals(), SOME_DIAPERS, prefs({ trackSleep: false }))).not.toContain(
			'sleep'
		);
	});

	it('returns every logged kind before preferences load', () => {
		expect(summaryRowKinds(totals(), SOME_DIAPERS, null)).toEqual(['sleep', 'feed', 'diapers']);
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
			dayMinutes: null,
			...overrides
		};
	}

	it('is true for a non-empty yesterday with no vitamin D entry', () => {
		expect(missedVitaminDYesterday(null, [timelineEvent()], YESTERDAY, PREFS)).toBe(true);
	});

	it('is false when yesterday holds a vitamin D entry', () => {
		const events = [
			timelineEvent(),
			timelineEvent({ id: 'y2', detail: { kind: 'vitaminD', drops: 5 } })
		];

		expect(missedVitaminDYesterday(null, events, YESTERDAY, PREFS)).toBe(false);
	});

	// A sleep from the day before yesterday that ran past midnight is listed in yesterday's section,
	// but nobody logged anything yesterday.
	it('ignores a session carried over into yesterday from the day before', () => {
		const carriedOver = timelineEvent({
			at: '2026-07-29T20:00:00Z',
			endedAt: '2026-07-30T04:00:00Z',
			detail: { kind: 'sleep', durationMinutes: 480 },
			dayMinutes: 360
		});

		expect(missedVitaminDYesterday(null, [carriedOver], YESTERDAY, PREFS)).toBe(false);
		expect(missedVitaminDYesterday(null, [carriedOver, timelineEvent()], YESTERDAY, PREFS)).toBe(
			true
		);
	});

	it('is false when yesterday is empty — the first-day-of-use guard', () => {
		expect(missedVitaminDYesterday(null, [], YESTERDAY, PREFS)).toBe(false);
	});

	it('is false whenever today’s dose is taken, regardless of yesterday', () => {
		expect(missedVitaminDYesterday(vitaminDSummary(), [timelineEvent()], YESTERDAY, PREFS)).toBe(
			false
		);
		expect(missedVitaminDYesterday(vitaminDSummary(), [], YESTERDAY, PREFS)).toBe(false);
	});

	it('is silenced by the warning switch and by vitamin D tracking being off', () => {
		const events = [timelineEvent()];

		expect(
			missedVitaminDYesterday(null, events, YESTERDAY, prefs({ vitaminDWarningEnabled: false }))
		).toBe(false);
		expect(missedVitaminDYesterday(null, events, YESTERDAY, prefs({ trackVitaminD: false }))).toBe(
			false
		);
	});

	it('is false before preferences load', () => {
		expect(missedVitaminDYesterday(null, [timelineEvent()], YESTERDAY, null)).toBe(false);
	});
});

describe('groupTimelineEvents', () => {
	function sleep(id: string, start: string, end: string | null, minutes: number): TimelineEvent {
		return {
			id,
			at: `2026-07-30T${start}:00Z`,
			endedAt: end ? `2026-07-30T${end}:00Z` : null,
			detail: { kind: 'sleep', durationMinutes: minutes },
			loggedByInitial: 'A',
			dayMinutes: minutes
		};
	}

	it('groups sleeps less than 15 minutes apart and counts only real sleep time', () => {
		const items = groupTimelineEvents([
			sleep('b', '15:25', '15:40', 15),
			sleep('a', '15:00', '15:15', 15)
		]);
		expect(items).toHaveLength(1);
		const group = items[0]!;
		if (group.kind !== 'sleepGroup') throw new Error('expected a group');
		expect(group.at).toBe('2026-07-30T15:00:00Z');
		expect(group.endedAt).toBe('2026-07-30T15:40:00Z');
		expect(group.totalMinutes).toBe(30);
		expect(group.events.map((e) => e.id)).toEqual(['b', 'a']);
	});

	it('keeps sleeps 15 minutes or more apart separate', () => {
		const items = groupTimelineEvents([
			sleep('b', '15:30', '15:40', 10),
			sleep('a', '15:00', '15:15', 15)
		]);
		expect(items.map((i) => i.kind)).toEqual(['event', 'event']);
	});

	it('splits at any other event between two sleeps', () => {
		const diaper: TimelineEvent = {
			id: 'd',
			at: '2026-07-30T15:20:00Z',
			endedAt: '2026-07-30T15:20:00Z',
			detail: { kind: 'diaper', diaperType: 'pee', size: null },
			loggedByInitial: 'A',
			dayMinutes: null
		};
		const items = groupTimelineEvents([
			sleep('b', '15:25', '15:40', 15),
			diaper,
			sleep('a', '15:00', '15:15', 15)
		]);
		expect(items.map((i) => i.kind)).toEqual(['event', 'event', 'event']);
	});

	it('still groups the back-to-back sleeps on either side of another event', () => {
		const feed: TimelineEvent = {
			id: 'f',
			at: '2026-07-30T14:50:00Z',
			endedAt: '2026-07-30T14:55:00Z',
			detail: { kind: 'bottle', amountMl: 60 },
			loggedByInitial: 'A',
			dayMinutes: null
		};
		const items = groupTimelineEvents([
			sleep('b', '15:25', '15:40', 15),
			sleep('a', '15:00', '15:15', 15),
			feed,
			sleep('z', '14:00', '14:45', 45)
		]);
		expect(items.map((i) => i.kind)).toEqual(['sleepGroup', 'event', 'event']);
	});

	it('does not change daily totals', () => {
		const events = [sleep('b', '15:25', '15:40', 15), sleep('a', '15:00', '15:15', 15)];
		expect(buildDailyTotals(events, FETCHED_AT, FETCHED_AT_ISO).sleepMinutes).toBe(30);
	});
});

describe('partialDayMinutes', () => {
	// 22:00 -> 06:00 Stockholm across the 07-30/07-31 midnight.
	const overnight: TimelineEvent = {
		id: 'e1',
		at: '2026-07-30T20:00:00Z',
		endedAt: '2026-07-31T04:00:00Z',
		detail: { kind: 'sleep', durationMinutes: 480 },
		loggedByInitial: 'A',
		dayMinutes: 360
	};

	it('gives each day its share of a session crossing midnight', () => {
		expect(partialDayMinutes(overnight, '2026-07-31')).toBe(360);
		expect(partialDayMinutes({ ...overnight, dayMinutes: 120 }, '2026-07-30')).toBe(120);
	});

	it('is null for a session inside the day', () => {
		const nap = { ...overnight, at: '2026-07-31T10:00:00Z', endedAt: '2026-07-31T11:00:00Z' };
		expect(
			partialDayMinutes(
				{ ...nap, dayMinutes: 60, detail: { kind: 'sleep', durationMinutes: 60 } },
				'2026-07-31'
			)
		).toBeNull();
	});

	it('is null for a running session', () => {
		expect(partialDayMinutes({ ...overnight, endedAt: null }, '2026-07-31')).toBeNull();
	});
});
