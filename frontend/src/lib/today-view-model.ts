// Pure transform from the real Today/timeline read endpoints to the Today page's render shape.
// Replaces `mock/state.svelte.ts`'s `seedTodayFromServer` bridge (R11) — no shared singleton, no
// localStorage; the Today page now owns this as page-local `$state`, rebuilt fresh on every
// refresh.

import { appHour } from '$lib/app-timezone';
import type {
	DiaperCounts,
	EventDetailResponse,
	EventResponse,
	FeedSummary,
	TodayResponse,
	VitaminDSummary
} from '$lib/events';
import type {
	ActiveBreastfeed,
	DiaperType,
	EventDetail,
	FeedDetail,
	TimelineEvent
} from '$lib/types';

export interface TodayViewModel {
	// Populated from the last *completed* sleep's end time (falling back to its start time when a
	// finished sleep somehow carries no end) — null while a sleep is actively running (the hero
	// card owns that state) or when there is no sleep history yet at all.
	awakeSince: string | null;
	activeBreastfeed: ActiveBreastfeed | null;
	lastSleep: { durationMinutes: number; endedAt: string } | null;
	lastFeed: { detail: FeedDetail; at: string } | null;
	lastDiaper: { diaperType: DiaperType; at: string } | null;
	diaperCounts: DiaperCounts;
	vitaminD: VitaminDSummary | null;
	/** Today's timeline, newest first. */
	events: TimelineEvent[];
	/** Yesterday's timeline, rendered as a second section below today's — at 01:00 a strictly
	 *  today-only screen is all but empty, which reads as data loss rather than as a quiet night.
	 *  A calendar-day split is used rather than a rolling 24h window so the boundary stays
	 *  predictable and both sections keep the backend's existing per-date endpoint. */
	yesterdayEvents: TimelineEvent[];
}

/** One rendered timeline heading and the rows beneath it. */
export interface TimelineSection {
	id: 'today' | 'yesterday';
	events: TimelineEvent[];
}

/** A pre-formatted status pair — built by the route (which owns `now` and the format.ts helpers)
 *  from whichever domain shape it describes, so the component rendering it stays presentational
 *  and shape-agnostic across sleep/feed/diaper. Used by the `TodayStatusPanel` tiles (last
 *  activity); the summary card has its own `SummaryRow` shape below. */
export interface TileStatus {
	value: string;
	meta?: string;
}

/** One `TodaySummaryCard` row: `total` is the bold figure flush with the card's right edge,
 *  `breakdown` the muted count beside the label. Neither is optional — the route builds a row only
 *  for a type that has something logged today, so a row always has both to say. `kind` is what the
 *  card maps to an icon and a label; it also keeps the rows in the status tile row's order without
 *  the card having to sort anything. */
export interface SummaryRow {
	kind: 'sleep' | 'feed' | 'diapers';
	total: string;
	breakdown: string;
}

/** Today's running tallies, for the summary card. Deliberately keeps breastfeed minutes and bottle
 *  millilitres apart — they are different units and the card prints both rather than inventing a
 *  combined "feeding" number. `DiaperCounts` is not copied in: it arrives whole from `/today` and
 *  is passed to the card as-is. */
export interface DailyTotals {
	sleepMinutes: number;
	sleepCount: number;
	breastfeedMinutes: number;
	bottleMl: number;
	/** Bottles and breastfeeds together — one number for "times fed today". */
	feedCount: number;
}

function elapsedMinutes(startedAt: string, now: Date): number {
	return Math.max(0, Math.round((now.getTime() - new Date(startedAt).getTime()) / 60_000));
}

/** Totals one day's timeline events for the summary card. Vitamin D and diapers are skipped —
 *  the strip above the card already reports the dose, and diaper counts come from `/today`.
 *
 *  `now` resolves the *running sleep only*, which is recomputed here as `now - at` so the total
 *  ticks with the route's minute interval instead of freezing at whatever the last fetch returned.
 *  A running breastfeed deliberately keeps its served `durationMinutes` instead: the backend sums
 *  the session's per-side segments including the open one (`EfEventService.MapFeedDetail`), which
 *  excludes paused time — recomputing it from `at` here would silently count the pauses. Sleep has
 *  no pause concept, so it has no such trap. */
export function buildDailyTotals(events: TimelineEvent[], now: Date): DailyTotals {
	const totals: DailyTotals = {
		sleepMinutes: 0,
		sleepCount: 0,
		breastfeedMinutes: 0,
		bottleMl: 0,
		feedCount: 0
	};

	for (const event of events) {
		switch (event.detail.kind) {
			case 'sleep':
				totals.sleepMinutes += event.endedAt
					? event.detail.durationMinutes
					: elapsedMinutes(event.at, now);
				totals.sleepCount += 1;
				break;
			case 'breastfeed':
				totals.breastfeedMinutes += event.detail.durationMinutes;
				totals.feedCount += 1;
				break;
			case 'bottle':
				totals.bottleMl += event.detail.amountMl;
				totals.feedCount += 1;
				break;
		}
	}

	return totals;
}

/** What the Today screen puts on the page, given a view-model. */
export interface TodayScreenLayout {
	/** Non-empty sections in render order. */
	sections: TimelineSection[];
	/** The "nothing logged yet today" card. */
	showEmptyCard: boolean;
	/** The last-sleep / last-feed / diaper-count row. */
	showStats: boolean;
}

/** Decides which of the Today screen's three blocks appear. Extracted from the route so the
 *  combinations are testable without a page harness — the interesting ones are asymmetric and easy
 *  to get subtly wrong:
 *
 *  - An empty day is dropped rather than rendering a bare heading over nothing. On a quiet morning
 *    the empty card already says today has nothing in it; an empty "Today" heading would just
 *    repeat that.
 *  - `showEmptyCard` is **today-only** — that card speaks about today specifically.
 *  - `showStats` counts **either day**, because the stat row reports the *last* sleep/feed/diaper,
 *    which are unbounded rather than today-scoped. After a busy night and a quiet morning the row
 *    still has something true to say, so it must not vanish with today's empty timeline.
 *  - A running breastfeed keeps the stats up and the empty card down on its own, with no logged
 *    event anywhere: it renders *in* the stat row. */
export function toTodayScreenLayout(model: TodayViewModel): TodayScreenLayout {
	const hasToday = model.events.length > 0;
	const hasEither = hasToday || model.yesterdayEvents.length > 0;

	return {
		sections: (
			[
				{ id: 'today', events: model.events },
				{ id: 'yesterday', events: model.yesterdayEvents }
			] satisfies TimelineSection[]
		).filter((section) => section.events.length > 0),
		showEmptyCard: !model.awakeSince && !hasToday && !model.activeBreastfeed,
		showStats: hasEither || model.activeBreastfeed !== null
	};
}

/** The Stockholm clock hour from which an untaken dose starts flagging as late. Exported so the
 *  boundary is asserted against this constant rather than a repeated `14` literal — and so the
 *  threshold stays a one-line edit (`spec.md`'s configurability trade-off). */
export const VITAMIN_D_WARNING_HOUR = 14;

/** True once today's dose is still `null` and the Stockholm clock has reached the warning hour.
 *  Independent of any pending/offline state by design (`spec.md`'s "independent of `pending`" edge
 *  case) — the tile that renders this decides how it composes with those separately.
 *
 *  `loaded` is what separates "no dose today" from "no data yet": the route renders its placeholder
 *  view-model (`vitaminD: null`) while the first `/today` fetch is still in flight, so without this
 *  every cold start after 14:00 would open on the warning skin and then drop it a moment later.
 *  A refresh that failed leaves this false too — the warning is a claim about today's dose, and a
 *  fetch that never landed is no grounds for making it. */
export function isVitaminDLate(
	vitaminD: VitaminDSummary | null,
	now: Date,
	loaded: boolean
): boolean {
	return loaded && vitaminD === null && appHour(now) >= VITAMIN_D_WARNING_HOUR;
}

/** True when today's dose is untaken, yesterday logged at least one event, and none of them was a
 *  vitamin D dose — a quiet note that yesterday's dose was never given. The empty-yesterday guard
 *  is what keeps a brand-new household's first morning from opening with a reproach (`spec.md`'s
 *  first-day-of-use edge case). */
export function missedVitaminDYesterday(
	vitaminD: VitaminDSummary | null,
	yesterdayEvents: TimelineEvent[]
): boolean {
	return (
		vitaminD === null &&
		yesterdayEvents.length > 0 &&
		!yesterdayEvents.some((event) => event.detail.kind === 'vitaminD')
	);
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
		case 'vitaminD':
			return { kind: 'vitaminD', drops: detail.drops };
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
 *  two-day event timeline) from a fresh `getToday`/`getEvents` response set. Every
 *  write path is real now, so a fresh server response — including a genuinely empty one — is
 *  always authoritative; unlike the old `seedTodayFromServer`, this never skips seeding to protect
 *  stale local state.
 *
 *  `events` and `yesterdayEvents` arrive already separated: each is one `/events?date=` response
 *  for a Stockholm calendar date, in the server's order. This function maps shapes — it does not
 *  decide which day a row belongs to, and does not re-sort. `diaperCounts` likewise comes straight
 *  from `/today`, which tallies the same Stockholm day the today timeline covers. */
export function buildTodayViewModel(
	today: TodayResponse,
	events: EventResponse[],
	yesterdayEvents: EventResponse[] = []
): TodayViewModel {
	const lastSleep =
		today.lastSleep && !today.lastSleep.isActive
			? {
					durationMinutes: today.lastSleep.durationMinutes ?? 0,
					endedAt: today.lastSleep.endedAt ?? today.lastSleep.startedAt
				}
			: null;

	const lastFeed = today.lastFeed ? toFeedDetail(today.lastFeed) : null;

	return {
		// The last *completed* sleep's end (already resolved above, with the same start-time
		// fallback) — null while a sleep is running or when there is no sleep history at all.
		awakeSince: lastSleep?.endedAt ?? null,
		activeBreastfeed: toActiveBreastfeed(today.lastFeed),
		lastSleep,
		lastFeed: lastFeed ? { detail: lastFeed, at: today.lastFeed!.at } : null,
		lastDiaper: today.lastDiaper,
		diaperCounts: today.diaperCounts,
		vitaminD: today.vitaminD,
		events: events.map(toTimelineEvent),
		yesterdayEvents: yesterdayEvents.map(toTimelineEvent)
	};
}

function toTimelineEvent(event: EventResponse): TimelineEvent {
	return {
		id: event.id,
		at: event.startTime,
		endedAt: toEndedAt(event),
		detail: toEventDetail(event.detail),
		loggedByInitial: event.loggedByName?.[0]?.toUpperCase() ?? '?'
	};
}
