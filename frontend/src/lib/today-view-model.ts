// Pure transform from the real Today/timeline read endpoints to the Today page's render shape.
// Replaces `mock/state.svelte.ts`'s `seedTodayFromServer` bridge (R11) — no shared singleton, no
// localStorage; the Today page now owns this as page-local `$state`, rebuilt fresh on every
// refresh.

import type {
	DiaperCounts,
	EventDetailResponse,
	EventResponse,
	FeedSummary,
	TodayResponse
} from '$lib/events';
import type {
	ActiveBreastfeed,
	DiaperType,
	EventDetail,
	FeedDetail,
	TimelineEvent
} from '$lib/types';

export interface TodayViewModel {
	// Deliberately always null: no live write path has set this field since R3–R6 replaced the
	// mock module's active-session writers — carried over as a currently-inert field, not fixed
	// here.
	awakeSince: string | null;
	activeBreastfeed: ActiveBreastfeed | null;
	lastSleep: { durationMinutes: number; endedAt: string } | null;
	lastFeed: { detail: FeedDetail; at: string } | null;
	lastDiaper: { diaperType: DiaperType; at: string } | null;
	diaperCounts: DiaperCounts;
	events: TimelineEvent[];
}

function toFeedDetail(feed: FeedSummary): FeedDetail | null {
	if (feed.kind === 'bottle') {
		return { kind: 'bottle', amountMl: feed.amountMl };
	}
	if (feed.isActive) {
		// A running session has no finished-feed summary to report: the Today page renders the
		// "last feed" card from `activeBreastfeed` (below) instead, showing the live side and
		// elapsed time in the same slot.
		return null;
	}
	return {
		kind: 'breastfeed',
		durationMinutes: feed.leftMinutes + feed.rightMinutes,
		leftMinutes: feed.leftMinutes,
		rightMinutes: feed.rightMinutes
	};
}

function toActiveBreastfeed(feed: FeedSummary | null): ActiveBreastfeed | null {
	if (feed?.kind !== 'breastfeed' || !feed.isActive || !feed.currentSide) {
		return null;
	}
	return {
		currentSide: feed.currentSide,
		currentSideStartedAt: feed.currentSideStartedAt,
		isPaused: feed.isPaused
	};
}

function toEventDetail(detail: EventDetailResponse): EventDetail {
	switch (detail.kind) {
		case 'sleep':
			return { kind: 'sleep', durationMinutes: detail.durationMinutes };
		case 'bottle':
			return { kind: 'bottle', amountMl: detail.amountMl };
		case 'breastfeed':
			return {
				kind: 'breastfeed',
				durationMinutes: detail.durationMinutes,
				leftMinutes: detail.leftMinutes,
				rightMinutes: detail.rightMinutes
			};
		case 'diaper':
			return { kind: 'diaper', diaperType: detail.diaperType };
	}
}

/** A still-running sleep/breastfeed has no end yet, so it reports `null` rather than the
 *  `endTime` the server may already carry. Only the durational kinds declare `isActive`; the
 *  instant kinds (bottle/diaper) fall through and keep their `endTime`, which the timeline
 *  ignores anyway because it picks the time-column shape by kind. */
function toEndedAt(event: EventResponse): string | null {
	return 'isActive' in event.detail && event.detail.isActive ? null : event.endTime;
}

/** Builds the Today screen's read-only view-model (last sleep/feed/diaper, diaper counts, and the
 *  event timeline) from a fresh `getToday`/`getEvents` response pair. Every
 *  write path is real now, so a fresh server response — including a genuinely empty one — is
 *  always authoritative; unlike the old `seedTodayFromServer`, this never skips seeding to protect
 *  stale local state. */
export function buildTodayViewModel(today: TodayResponse, events: EventResponse[]): TodayViewModel {
	const lastSleep =
		today.lastSleep && !today.lastSleep.isActive
			? {
					durationMinutes: today.lastSleep.durationMinutes ?? 0,
					endedAt: today.lastSleep.endedAt ?? today.lastSleep.startedAt
				}
			: null;

	const lastFeed = today.lastFeed ? toFeedDetail(today.lastFeed) : null;

	return {
		awakeSince: null,
		activeBreastfeed: toActiveBreastfeed(today.lastFeed),
		lastSleep,
		lastFeed: lastFeed ? { detail: lastFeed, at: today.lastFeed!.at } : null,
		lastDiaper: today.lastDiaper,
		diaperCounts: today.diaperCounts,
		events: events.map((event) => ({
			id: event.id,
			at: event.startTime,
			endedAt: toEndedAt(event),
			detail: toEventDetail(event.detail),
			loggedByInitial: event.loggedByName?.[0]?.toUpperCase() ?? '?'
		}))
	};
}
