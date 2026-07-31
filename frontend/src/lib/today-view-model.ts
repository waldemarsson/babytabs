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

// ── Local calendar days ───────────────────────────────────────────────────────
// The backend buckets `/events?date=` by *UTC* calendar day (`EfEventService.GetEventsForDateAsync`
// — a baby has no timezone field, an accepted MVP simplification). The timeline renders every row
// with `formatClockTime`, which is *local*, and labels the two sections "Today" and "Yesterday" —
// also local words. Those only agree at offset 0. In Stockholm (UTC+2) the UTC day 2026-08-01 runs
// from local 02:00 that day to local 02:00 the next, so a 01:00 night feed lands under
// "Yesterday", and between local midnight and 02:00 both headings are a full day out.
//
// Fixed here rather than in the backend: the day boundary is resolved client-side, where the
// viewer's zone actually is. The cost is one extra fetch — a local day straddles two UTC days, so
// covering local today + yesterday takes three of them.

/** `YYYY-MM-DD` in UTC — the spelling `/events?date=` expects. */
function utcDateString(at: Date): string {
	return at.toISOString().slice(0, 10);
}

/** Local midnight `daysAgo` days back from `now`. The `Date` constructor normalizes an
 *  out-of-range day-of-month, so month and year boundaries need no special-casing. */
function localMidnight(now: Date, daysAgo: number): Date {
	return new Date(now.getFullYear(), now.getMonth(), now.getDate() - daysAgo);
}

/** Identifies a local calendar day. Deliberately not an ISO string: this only ever gets compared
 *  to another key from the same function, so the parts need no padding. */
function localDayKey(at: Date): string {
	return `${at.getFullYear()}-${at.getMonth()}-${at.getDate()}`;
}

/** The UTC calendar dates that must be fetched to fully cover the `dayCount` most recent *local*
 *  calendar days. Derived from each day's real endpoints rather than assumed, because which UTC
 *  days a local day touches depends on the sign of the offset: Stockholm needs `[D, D-1, D-2]`,
 *  New York `[D+1, D, D-1]`. Returns 2 dates at UTC itself, 3 anywhere else. */
export function utcDatesForLocalDays(now: Date, dayCount: number): string[] {
	const dates = new Set<string>();
	for (let daysAgo = 0; daysAgo < dayCount; daysAgo++) {
		dates.add(utcDateString(localMidnight(now, daysAgo)));
		// The day's last instant, not the next day's midnight — that would pull in a spurious
		// fourth date whenever a local midnight lands exactly on a UTC one.
		dates.add(utcDateString(new Date(localMidnight(now, daysAgo - 1).getTime() - 1)));
	}
	return [...dates];
}

/** Splits a pooled event list into local-calendar today and yesterday, newest first.
 *
 *  The sort is done here rather than inherited from the server: the pool concatenates several
 *  per-UTC-day responses, each internally ordered but not with respect to the others, and a single
 *  local day draws rows from two of them. Without it the section reads `01:00, 23:30, 22:00`.
 *
 *  Anything outside both days is dropped — `utcDatesForLocalDays` over-fetches by design. */
export function splitByLocalDay(
	events: EventResponse[],
	now: Date
): { todayEvents: EventResponse[]; yesterdayEvents: EventResponse[] } {
	const todayKey = localDayKey(now);
	const yesterdayKey = localDayKey(localMidnight(now, 1));

	const todayEvents: EventResponse[] = [];
	const yesterdayEvents: EventResponse[] = [];
	for (const event of events) {
		const key = localDayKey(new Date(event.startTime));
		if (key === todayKey) {
			todayEvents.push(event);
		} else if (key === yesterdayKey) {
			yesterdayEvents.push(event);
		}
	}

	const newestFirst = (a: EventResponse, b: EventResponse) =>
		new Date(b.startTime).getTime() - new Date(a.startTime).getTime();
	return {
		todayEvents: todayEvents.sort(newestFirst),
		yesterdayEvents: yesterdayEvents.sort(newestFirst)
	};
}

/** Tallies the Today screen's diaper counter from local-today's timeline events.
 *
 *  Recomputed client-side rather than taken from `/today`'s `diaperCounts`, which is a *UTC*-day
 *  tally (`TodaysDiapersQuery`) and would otherwise disagree with the local-day timeline directly
 *  above it — "2 today" over three visible diaper rows. Mirrors the backend's rule: `both` counts
 *  toward pee *and* poop, and only a genuinely empty diaper counts as `nothing`. */
function countDiapers(events: EventResponse[]): DiaperCounts {
	const counts: DiaperCounts = { total: 0, pee: 0, poop: 0, nothing: 0 };
	for (const event of events) {
		if (event.detail.kind !== 'diaper') continue;
		counts.total++;
		if (event.detail.diaperType === 'pee' || event.detail.diaperType === 'both') counts.pee++;
		if (event.detail.diaperType === 'poop' || event.detail.diaperType === 'both') counts.poop++;
		if (event.detail.diaperType === 'nothing') counts.nothing++;
	}
	return counts;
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
 *  two-day event timeline) from a fresh `getToday`/`getEvents` response set. Every
 *  write path is real now, so a fresh server response — including a genuinely empty one — is
 *  always authoritative; unlike the old `seedTodayFromServer`, this never skips seeding to protect
 *  stale local state.
 *
 *  `events` and `yesterdayEvents` are expected pre-split by `splitByLocalDay` — this function maps
 *  shapes, it does not decide which day a row belongs to. `diaperCounts` is tallied from `events`
 *  alone, so it stays a today-only figure while the timeline reaches back into yesterday. */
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
		awakeSince: null,
		activeBreastfeed: toActiveBreastfeed(today.lastFeed),
		lastSleep,
		lastFeed: lastFeed ? { detail: lastFeed, at: today.lastFeed!.at } : null,
		lastDiaper: today.lastDiaper,
		diaperCounts: countDiapers(events),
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
