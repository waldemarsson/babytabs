import { describe, expect, it } from 'vitest';
import type { EventResponse, TodayResponse } from '$lib/events';
import { buildTodayViewModel } from '$lib/today-view-model';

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
	});

	it('passes the diaper summary straight through', () => {
		const diaperCounts = { total: 3, pee: 2, poop: 1, nothing: 0 };
		const lastDiaper = { diaperType: 'poop' as const, at: '2026-07-30T11:00:00Z' };

		const model = buildTodayViewModel(today({ diaperCounts, lastDiaper }), []);

		expect(model.diaperCounts).toEqual(diaperCounts);
		expect(model.lastDiaper).toEqual(lastDiaper);
	});
});
