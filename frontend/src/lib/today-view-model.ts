// Pure transform from the real Today/timeline read endpoints to the Today page's render shape.
// Replaces `mock/state.svelte.ts`'s `seedTodayFromServer` bridge (R11) — no shared singleton, no
// localStorage; the Today page now owns this as page-local `$state`, rebuilt fresh on every
// refresh.

import { appDateString, appHour, timelineDates } from '#lib/app-timezone.js';
import type {
	DiaperCounts,
	EventDetailResponse,
	EventResponse,
	FeedSummary,
	TodayResponse,
	VitaminDSummary
} from '#lib/events.js';
import type { HouseholdPreferences } from '#lib/households.js';
import type {
	ActiveBreastfeed,
	DiaperSize,
	DiaperType,
	EventDetail,
	FeedDetail,
	TimelineEvent
} from '#lib/types.js';

export interface TodayViewModel {
	// Populated from the last *completed* sleep's end time (falling back to its start time when a
	// finished sleep somehow carries no end) — null while a sleep is actively running (the hero
	// card owns that state) or when there is no sleep history yet at all.
	awakeSince: string | null;
	activeBreastfeed: ActiveBreastfeed | null;
	lastSleep: { durationMinutes: number; endedAt: string } | null;
	lastFeed: { detail: FeedDetail; at: string } | null;
	lastDiaper: { diaperType: DiaperType; size: DiaperSize | null; at: string } | null;
	diaperCounts: DiaperCounts;
	vitaminD: VitaminDSummary | null;
	/** Today's timeline, newest first. */
	events: TimelineEvent[];
	/** Yesterday's timeline, rendered as a second section below today's — at 01:00 a strictly
	 *  today-only screen is all but empty, which reads as data loss rather than as a quiet night.
	 *  A calendar-day split is used rather than a rolling 24h window so the boundary stays
	 *  predictable and both sections keep the backend's existing per-date endpoint. A sleep or
	 *  breastfeed crossing midnight is listed in both, each copy carrying its own day's minutes. */
	yesterdayEvents: TimelineEvent[];
	/** When the two `/events?date=` lists were requested (ISO). A running sleep's served
	 *  `dayMinutes` is a snapshot as of then, so the totals add the time elapsed since. */
	fetchedAt: string;
	/** The Stockholm `YYYY-MM-DD` date `events` was fetched for. */
	todayDate: string;
	/** The Stockholm `YYYY-MM-DD` date `yesterdayEvents` was fetched for. */
	yesterdayDate: string;
}

/** One rendered timeline heading and the rows beneath it. */
export interface TimelineSection {
	id: 'today' | 'yesterday';
	/** The Stockholm `YYYY-MM-DD` date this section's rows were fetched for — what a row's start is
	 *  compared against to mark a session carried over from the day before. */
	date: string;
	events: TimelineEvent[];
}

/** Sleeps whose gap (previous end → next start) is shorter than this render as one timeline row. */
export const SLEEP_GROUP_GAP_MINUTES = 15;

/** Two or more sleeps close enough together to render as a single timeline row. */
export interface SleepGroup {
	kind: 'sleepGroup';
	/** The newest member's id — stable key for the row and its expanded state. */
	id: string;
	/** Members, in the same (newest-first) order they arrived in. */
	events: TimelineEvent[];
	/** Start of the earliest member. */
	at: string;
	/** End of the latest member, or null while that member is still running. */
	endedAt: string | null;
	/** Real sleep time: the members' own minutes summed, never the gaps between them. */
	totalMinutes: number;
}

export type TimelineItem = { kind: 'event'; event: TimelineEvent } | SleepGroup;

/** Collapses back-to-back sleeps less than {@link SLEEP_GROUP_GAP_MINUTES} apart into one
 *  {@link SleepGroup}. Any other event between two sleeps (a feed, a diaper) ends the group, so a
 *  group never spans an event listed outside it and the timeline stays in time order.
 *  Display only: daily totals and counts are still computed from the underlying events, so only
 *  real sleep time is counted. The group takes the place of its newest member. */
export function groupTimelineEvents(events: TimelineEvent[]): TimelineItem[] {
	const chronological = [...events].sort(
		(a, b) => new Date(a.at).getTime() - new Date(b.at).getTime()
	);

	const clusters: TimelineEvent[][] = [];
	let current: TimelineEvent[] | null = null;
	for (const event of chronological) {
		if (event.detail.kind !== 'sleep') {
			current = null;
			continue;
		}
		const previous = current?.[current.length - 1];
		const gapMs =
			previous?.endedAt != null
				? new Date(event.at).getTime() - new Date(previous.endedAt).getTime()
				: Infinity;
		if (current && gapMs < SLEEP_GROUP_GAP_MINUTES * 60_000) current.push(event);
		else clusters.push((current = [event]));
	}

	const groupByNewestId = new Map<string, SleepGroup>();
	const hidden = new Set<string>();
	for (const cluster of clusters) {
		if (cluster.length < 2) continue;
		const first = cluster[0]!;
		const last = cluster[cluster.length - 1]!;
		const ordered = events.filter((e) => cluster.includes(e));
		const newest = ordered[0]!;
		groupByNewestId.set(newest.id, {
			kind: 'sleepGroup',
			id: newest.id,
			events: ordered,
			at: first.at,
			endedAt: last.endedAt,
			totalMinutes: cluster.reduce(
				(sum, e) =>
					sum + (e.dayMinutes ?? (e.detail.kind === 'sleep' ? e.detail.durationMinutes : 0)),
				0
			)
		});
		for (const e of ordered.slice(1)) hidden.add(e.id);
	}

	const items: TimelineItem[] = [];
	for (const event of events) {
		if (hidden.has(event.id)) continue;
		items.push(groupByNewestId.get(event.id) ?? { kind: 'event', event });
	}
	return items;
}

/** Identifies one rendered timeline row. An event id alone is not enough: a session crossing
 *  midnight is listed in both sections, and row state (delete confirmation, pending delete, a
 *  press in progress) must react on the copy that was touched, not on both. */
export interface TimelineRowKey {
	sectionId: TimelineSection['id'];
	eventId: string;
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
 *  Minutes come from each row's served `dayMinutes` — only the part of the session inside this day
 *  — so a sleep or breastfeed crossing midnight counts its own share on each day, and once per day
 *  in the counts. (A breastfeed paused across midnight still counts as a feed on the later day with
 *  zero minutes — rare, and accepted.) `durationMinutes` is only a fallback for a row served
 *  without `dayMinutes`.
 *
 *  `now` resolves the *running sleep only*: its served minutes are a snapshot as of `fetchedAt`, so
 *  the time elapsed since then is added on top and the total ticks with the route's minute interval
 *  instead of freezing at whatever the last fetch returned. Counting forward from the fetch rather
 *  than back from `at` is what keeps a sleep that started yesterday from adding yesterday's hours
 *  here, with no Stockholm-midnight math on the client. A running breastfeed deliberately keeps its
 *  served minutes instead: the backend sums the session's per-side segments including the open one,
 *  which excludes paused time — ticking it forward would silently count a pause in progress. */
export function buildDailyTotals(
	events: TimelineEvent[],
	now: Date,
	fetchedAt: string
): DailyTotals {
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
				totals.sleepMinutes +=
					(event.dayMinutes ?? event.detail.durationMinutes) +
					(event.endedAt ? 0 : elapsedMinutes(fetchedAt, now));
				totals.sleepCount += 1;
				break;
			case 'breastfeed':
				totals.breastfeedMinutes += event.dayMinutes ?? event.detail.durationMinutes;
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
 *  - An empty day is dropped rather than rendering a bare heading over nothing. A session carried
 *    over from yesterday is enough to make today non-empty — it is in today's list. On a quiet morning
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
				{ id: 'today', date: model.todayDate, events: model.events },
				{ id: 'yesterday', date: model.yesterdayDate, events: model.yesterdayEvents }
			] satisfies TimelineSection[]
		).filter((section) => section.events.length > 0),
		showEmptyCard: !model.awakeSince && !hasToday && !model.activeBreastfeed,
		showStats: hasEither || model.activeBreastfeed !== null
	};
}

/** One of the four things a household can choose to track — the status grid's tiles, in render
 *  order. */
export type TrackedKind = 'sleep' | 'feed' | 'diaper' | 'vitaminD';

/** Whether a durational session is currently running, per kind. Only sleep and breastfeeding can
 *  be, and both matter here for the same reason: see `enabledTileKinds`. */
export interface RunningSessions {
	sleep: boolean;
	feed: boolean;
}

const TILE_ORDER: TrackedKind[] = ['sleep', 'feed', 'diaper', 'vitaminD'];

/** Absent preferences mean *not yet known*, and the two directions are deliberately asymmetric:
 *  unknown configuration never removes functionality (all four tiles render) and never adds a nag
 *  (no warning fires). One rule, applied by every function below, so a slow household fetch can
 *  neither blank the screen nor invent a reproach. */
function tracks(preferences: HouseholdPreferences | null, kind: TrackedKind): boolean {
	if (!preferences) return true;
	switch (kind) {
		case 'sleep':
			return preferences.trackSleep;
		case 'feed':
			return preferences.trackFeed;
		case 'diaper':
			return preferences.trackDiaper;
		case 'vitaminD':
			return preferences.trackVitaminD;
	}
}

/** The status tiles to render, in the fixed sleep/feed/diaper/vitamin D order.
 *
 *  A **running session always keeps its tile**, even with its type switched off. The tile *is* the
 *  stop control for a running sleep, and the way into the live breastfeed screen — hiding it would
 *  leave a caregiver with a timer counting up and no visible way to end it. The toggle takes
 *  effect for that kind as soon as nothing is running, which is why this reads the live session
 *  state rather than being a pure function of the preferences. */
export function enabledTileKinds(
	preferences: HouseholdPreferences | null,
	running: RunningSessions
): TrackedKind[] {
	return TILE_ORDER.filter(
		(kind) =>
			tracks(preferences, kind) ||
			(kind === 'sleep' && running.sleep) ||
			(kind === 'feed' && running.feed)
	);
}

/** Which daily-summary rows qualify: a row appears when its type is tracked *and* has something
 *  logged today. Deliberately not the running-session exception `enabledTileKinds` makes — a
 *  summary row is a tally, not a control, so hiding one strands nobody.
 *
 *  Diapers count from `/today`'s tallies rather than the timeline totals, matching where the route
 *  reads each figure from. */
export function summaryRowKinds(
	totals: DailyTotals,
	diaperCounts: DiaperCounts,
	preferences: HouseholdPreferences | null
): SummaryRow['kind'][] {
	const kinds: SummaryRow['kind'][] = [];
	if (tracks(preferences, 'sleep') && totals.sleepCount > 0) kinds.push('sleep');
	if (tracks(preferences, 'feed') && totals.feedCount > 0) kinds.push('feed');
	if (tracks(preferences, 'diaper') && diaperCounts.total > 0) kinds.push('diapers');
	return kinds;
}

/** True once today's dose is still `null` and the app clock has reached the household's warning
 *  hour. Independent of any pending/offline state by design (`spec.md`'s "independent of `pending`"
 *  edge case) — the tile that renders this decides how it composes with those separately.
 *
 *  Three things silence it outright: vitamin D not being tracked, the warning switch being off,
 *  and preferences not having loaded (per the absence rule above — an unknown configuration must
 *  not nag at the old hard-coded 14:00 and then re-decide once the real hour arrives).
 *
 *  `loaded` is what separates "no dose today" from "no data yet": the route renders its placeholder
 *  view-model (`vitaminD: null`) while the first `/today` fetch is still in flight, so without this
 *  every cold start after the warning hour would open on the warning skin and then drop it a moment
 *  later. A refresh that failed leaves this false too — the warning is a claim about today's dose,
 *  and a fetch that never landed is no grounds for making it. */
export function isVitaminDLate(
	vitaminD: VitaminDSummary | null,
	now: Date,
	loaded: boolean,
	preferences: HouseholdPreferences | null
): boolean {
	if (!warningApplies(preferences)) return false;
	return loaded && vitaminD === null && appHour(now) >= preferences.vitaminDWarningHour;
}

/** True when today's dose is untaken, yesterday logged at least one event, and none of them was a
 *  vitamin D dose — a quiet note that yesterday's dose was never given. The empty-yesterday guard
 *  is what keeps a brand-new household's first morning from opening with a reproach (`spec.md`'s
 *  first-day-of-use edge case). Only events that *started* on `yesterdayDate` count as yesterday
 *  having logged something: a sleep carried over from the day before is listed in yesterday's
 *  section too, but nobody logged it yesterday.
 *
 *  Rides the warning switch rather than the tracking toggle alone: it is the same family of nag as
 *  the late warning, so silencing one silences both. */
export function missedVitaminDYesterday(
	vitaminD: VitaminDSummary | null,
	yesterdayEvents: TimelineEvent[],
	yesterdayDate: string,
	preferences: HouseholdPreferences | null
): boolean {
	if (!warningApplies(preferences)) return false;
	const startedYesterday = yesterdayEvents.filter((event) => !startedBefore(event, yesterdayDate));
	return (
		vitaminD === null &&
		startedYesterday.length > 0 &&
		!startedYesterday.some((event) => event.detail.kind === 'vitaminD')
	);
}

/** Whether `event` started on a Stockholm day before `date` (`YYYY-MM-DD`) — i.e. it is a session
 *  carried over into that day's list from an earlier one. `YYYY-MM-DD` strings order the same as
 *  the dates they name, so a string comparison is a date comparison. */
export function startedBefore(event: Pick<TimelineEvent, 'at'>, date: string): boolean {
	return appDateString(new Date(event.at)) < date;
}

/** Whether `event` started on or before `date` and ended on a later Stockholm day — i.e. it is a
 *  session that ran past midnight out of that day's list. A running session has no end yet, so it
 *  never does. */
export function endedAfter(event: Pick<TimelineEvent, 'at' | 'endedAt'>, date: string): boolean {
	return (
		event.endedAt != null &&
		appDateString(new Date(event.at)) <= date &&
		appDateString(new Date(event.endedAt)) > date
	);
}

/** The minutes of a finished session that fall inside the section's day, when it crossed midnight
 *  and only part of it counts there — the share the day's totals add, shown so the row's own
 *  duration and the totals visibly agree. Null when the whole session counts, and for a running
 *  session, whose served minutes are only a snapshot. */
export function partialDayMinutes(event: TimelineEvent, date: string): number | null {
	if (event.endedAt == null || event.dayMinutes == null) return null;
	if (event.detail.kind !== 'sleep' && event.detail.kind !== 'breastfeed') return null;
	if (!startedBefore(event, date) && !endedAfter(event, date)) return null;
	return event.dayMinutes < event.detail.durationMinutes ? event.dayMinutes : null;
}

/** Narrows to a loaded preference set that both tracks vitamin D and wants to be warned — the
 *  shared precondition of the two nags above. */
function warningApplies(
	preferences: HouseholdPreferences | null
): preferences is HouseholdPreferences {
	return !!preferences && preferences.trackVitaminD && preferences.vitaminDWarningEnabled;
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
			return { kind: 'diaper', diaperType: detail.diaperType, size: detail.size };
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
 *  decide which day a row belongs to, and does not re-sort; a session crossing midnight arrives in
 *  both lists and stays in both. `diaperCounts` likewise comes straight from `/today`, which
 *  tallies the same Stockholm day the today timeline covers.
 *
 *  `fetchedAt` is the instant the caller resolved its dates from (`timelineDates(fetchedAt)`); the
 *  two section dates are re-derived from it here so they can never disagree with what was asked
 *  for. */
export function buildTodayViewModel(
	today: TodayResponse,
	events: EventResponse[],
	yesterdayEvents: EventResponse[],
	fetchedAt: Date
): TodayViewModel {
	const lastSleep =
		today.lastSleep && !today.lastSleep.isActive
			? {
					durationMinutes: today.lastSleep.durationMinutes ?? 0,
					endedAt: today.lastSleep.endedAt ?? today.lastSleep.startedAt
				}
			: null;

	const lastFeed = today.lastFeed ? toFeedDetail(today.lastFeed) : null;
	const [todayDate, yesterdayDate] = timelineDates(fetchedAt);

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
		yesterdayEvents: yesterdayEvents.map(toTimelineEvent),
		fetchedAt: fetchedAt.toISOString(),
		todayDate,
		yesterdayDate
	};
}

function toTimelineEvent(event: EventResponse): TimelineEvent {
	return {
		id: event.id,
		at: event.startTime,
		endedAt: toEndedAt(event),
		detail: toEventDetail(event.detail),
		loggedByInitial: event.loggedByName?.[0]?.toUpperCase() ?? '?',
		dayMinutes: event.dayMinutes
	};
}
