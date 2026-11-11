<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '#lib/components/Avatar.svelte';
	import OfflineBanner from '#lib/components/OfflineBanner.svelte';
	import PullToRefresh from '#lib/components/PullToRefresh.svelte';
	import Timeline from '#lib/components/Timeline.svelte';
	import TodayStatusPanel from '#lib/components/TodayStatusPanel.svelte';
	import TodaySummaryCard from '#lib/components/TodaySummaryCard.svelte';
	import SleepIcon from '#lib/components/icons/SleepIcon.svelte';
	import BreastIcon from '#lib/components/icons/BreastIcon.svelte';
	import ChartsIcon from '#lib/components/icons/GrowthIcon.svelte';
	import LeapIcon from '#lib/components/icons/LeapIcon.svelte';
	import DevelopmentCard from '#lib/components/DevelopmentCard.svelte';
	import { buildNoteStates, currentNote } from '#lib/development-notes.js';
	import { buildLeapStates, cardLeap, leapOrigin, type LeapMark } from '#lib/leap-schedule.js';
	import { getLeapMarks } from '#lib/leaps.js';
	import {
		formatBabyAge,
		formatDiaperBreakdown,
		formatDiaperType,
		formatElapsedSince,
		formatFeedSummary,
		formatFeedTotal,
		formatRelativeTime,
		formatSleepTotal,
		greeting
	} from '#lib/format.js';
	import { invalidateMeCache } from '#lib/auth.js';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import {
		getCurrentHousehold,
		invalidateHouseholdCache,
		type HouseholdBaby,
		type HouseholdPreferences
	} from '#lib/households.js';
	import { deleteEvent, getEvents, getToday, type EventResponse } from '#lib/events.js';
	import {
		buildDailyTotals,
		buildTodayViewModel,
		enabledTileKinds,
		isVitaminDLate,
		missedVitaminDYesterday,
		summaryRowKinds,
		toTodayScreenLayout,
		type SummaryRow,
		type TileStatus,
		type TimelineRowKey,
		type TodayViewModel
	} from '#lib/today-view-model.js';
	import { appDateString, timelineDates } from '#lib/app-timezone.js';
	import type { EventDetail, FeedDetail } from '#lib/types.js';
	import { startSleep, stopSleep } from '#lib/sleep.js';
	import { logVitaminD, logVitaminDWithRecovery } from '#lib/vitamin-d.js';
	import { isOnline } from '#lib/online.svelte.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let now = $state(new Date());
	let baby: HouseholdBaby | null = $state(null);
	// What the household tracks. Null only in the window before the household response lands —
	// `today-view-model.ts` treats that as "not yet known" rather than as "tracks nothing", so no
	// tile ever flickers away and no warning fires on a configuration nobody has read yet.
	let preferences: HouseholdPreferences | null = $state(null);
	let activeSleepEventId = $state<string | null>(null);
	let activeSleepStartedAt = $state<string | null>(null);
	let sleepActionPending = $state(false);
	let sleepActionError = $state('');
	let vitaminDActionPending = $state(false);
	let vitaminDActionError = $state('');
	// Keyed by section as well as event id: a session crossing midnight is listed under both days,
	// and only the copy that was held should show the prompt.
	let deleteConfirmRow = $state<TimelineRowKey | null>(null);
	let deletePendingRow = $state<TimelineRowKey | null>(null);
	let deleteActionError = $state('');
	let eventsById: Record<string, EventResponse> = $state({});

	function emptyToday(): TodayViewModel {
		const fetchedAt = new Date();
		const [todayDate, yesterdayDate] = timelineDates(fetchedAt);
		return {
			awakeSince: null,
			activeBreastfeed: null,
			lastSleep: null,
			lastFeed: null,
			lastDiaper: null,
			diaperCounts: { total: 0, pee: 0, poop: 0, empty: 0 },
			vitaminD: null,
			events: [],
			yesterdayEvents: [],
			fetchedAt: fetchedAt.toISOString(),
			todayDate,
			yesterdayDate
		};
	}

	let today: TodayViewModel = $state(emptyToday());

	// Whether `today` holds a real server response yet, as opposed to the placeholder above. The
	// page shell renders as soon as the baby guard resolves (before the first fetch lands), so
	// anything that reads an *absence* out of the view-model has to know the difference — see
	// `isVitaminDLate`. Stays true from the first successful fetch onwards: a later failed refresh
	// leaves the last-known data on screen, which is still real data.
	let loaded = $state(false);

	// An installed PWA resumes this document instead of reloading it, so without a resume trigger
	// the screen keeps showing whatever was fetched when the app was last opened — stale as soon as
	// the other caregiver logs anything. Throttled so rapid app-switching doesn't refetch on every
	// flick; an explicit pull-to-refresh bypasses it entirely.
	const RESUME_REFRESH_STALE_MS = 30_000;
	let lastFetchedAt = 0;

	$effect(() => {
		requireOnboardedBaby().then((result) => {
			if (!result) return;
			baby = result;
			status = 'ready';

			// Free: the guard just resolved through the same 60s-cached `getCurrentHousehold()`, so
			// this is a cache read rather than a second round trip. Kept off the `await` above so a
			// household fetch that somehow fails can't hold the screen back — preferences simply
			// stay null, which renders everything and warns about nothing.
			readPreferences();
			// Deliberately *not* `refreshQuietly()`: that goes through `refresh()`, which drops the
			// identity and household caches the guard populated microseconds ago and would refetch
			// `/households/current` on the landing screen's critical path. Nothing here is stale yet —
			// dropping those caches is what resume and pull are for, not a cold start.
			refreshTodayAndTimeline().catch(() => {});
		});
	});

	/** Pulls the household's tracking preferences out of the (cached) household response. Failure is
	 *  swallowed for the same reason `refreshQuietly` swallows its own: this is a background read on
	 *  a screen that has something useful to show either way. */
	function readPreferences(): Promise<void> {
		return getCurrentHousehold()
			.then((household) => {
				if (household) preferences = household.preferences;
			})
			.catch(() => {});
	}

	function syncActiveSleepState(todayResponse: Awaited<ReturnType<typeof getToday>>): void {
		if (todayResponse.lastSleep?.isActive) {
			activeSleepStartedAt = todayResponse.lastSleep.startedAt;
			activeSleepEventId = todayResponse.lastSleep.eventId;
			return;
		}

		activeSleepStartedAt = null;
		activeSleepEventId = null;
	}

	async function refreshTodayAndTimeline(): Promise<void> {
		if (!baby) return;
		const babyId = baby.id;
		// The clock is read once, so the two dates can't straddle a midnight. Deliberately not the
		// `now` $state: this runs from an $effect, and reading a rune here would make the refresh a
		// dependency of the minute-tick.
		//
		// Yesterday is fetched alongside today so the timeline still has something to show in the
		// small hours; it rides the same round trip rather than lazy-loading on scroll. Two named
		// Stockholm dates, each rendered as its own section — the backend owns the day boundary
		// (`AppTimeZone.DayRange`) and which rows overlap each day, so there is nothing to
		// over-fetch or re-bucket here. A sleep or breastfeed crossing midnight comes back in both
		// lists, each copy carrying its own day's `dayMinutes` — which is why `eventsById` below is
		// only ever an id → event lookup and never a source of per-day minutes.
		const fetchedAt = new Date();
		const [todayDate, yesterdayDate] = timelineDates(fetchedAt);
		const [todayResponse, todayEvents, yesterdayEvents] = await Promise.all([
			getToday(babyId, todayDate),
			getEvents(babyId, todayDate),
			getEvents(babyId, yesterdayDate)
		]);
		eventsById = Object.fromEntries(
			[...todayEvents, ...yesterdayEvents].map((event) => [event.id, event])
		);
		today = buildTodayViewModel(todayResponse, todayEvents, yesterdayEvents, fetchedAt);
		loaded = true;
		syncActiveSleepState(todayResponse);
		// Stamped here, not in `refresh()`, so every fetch path feeds the resume throttle — a
		// stop-sleep or delete refetch is just as good as a resume refetch for freshness.
		lastFetchedAt = Date.now();
	}

	/** Refetch plus a drop of the 60s identity/household caches (`getMe`/`getCurrentHousehold`).
	 *  Only for resume and pull — those are the moments another caregiver's device may have changed
	 *  the baby list. Mutation refetches deliberately stay on `refreshTodayAndTimeline()` so they
	 *  don't reintroduce the redundant `/auth/me` + `/households/current` round trips the
	 *  page-load-perf trail removed. */
	async function refresh(): Promise<void> {
		invalidateMeCache();
		invalidateHouseholdCache();
		// Re-read the household alongside today's data, not just drop its cache: resume and pull are
		// how this device learns that the *other* caregiver changed what the household tracks. The
		// invalidation above is what makes this a real request rather than a cache hit.
		await Promise.all([readPreferences(), refreshTodayAndTimeline()]);
	}

	/** `refresh()` for the triggers that fire on their own (resume, pull) rather than from a user
	 *  action with its own error slot: a transient network failure leaves the last-known data on
	 *  screen instead of blanking it or throwing an error banner over it. Mount does *not* come
	 *  through here — see the effect above. */
	function refreshQuietly(): Promise<void> {
		return refresh().catch(() => {});
	}

	function refreshIfStale() {
		if (document.visibilityState !== 'visible') return;
		if (Date.now() - lastFetchedAt <= RESUME_REFRESH_STALE_MS) return;
		// Re-anchor the relative-time labels too, otherwise "2h ago" stays up to one interval
		// tick behind on resume.
		now = new Date();
		refreshQuietly();
	}

	// `pageshow` also fires on a cold load — after the mount fetch is already in flight but
	// before it resolves, so an unguarded handler would wipe the identity caches the guard
	// had just populated and fire a duplicate Today/events pair. `persisted` is true only for
	// the bfcache restore this is here to catch.
	function refreshIfRestored(event: PageTransitionEvent) {
		if (event.persisted) refreshIfStale();
	}

	$effect(() => {
		const id = setInterval(() => (now = new Date()), 30_000);
		return () => clearInterval(id);
	});

	const online = $derived(isOnline());
	/** Which of the empty-card/timeline blocks appear. The status tile row and vitamin D strip are
	 *  unconditional (see `TodayStatusPanel`) — they are the entry points, so `showStats` no longer
	 *  gates anything on this screen. */
	const layout = $derived(toTodayScreenLayout(today));

	function breastSideLabel(side: 'left' | 'right'): string {
		return side === 'left' ? t().today.breast.left : t().today.breast.right;
	}

	/** Time-since on the *current side*, matching the breastfeed screen's own timer rather than the
	 *  whole session. Empty while paused — there's no open segment ticking, so the card shows the
	 *  paused label in this slot instead. */
	const activeFeedElapsed = $derived.by(() => {
		const active = today.activeBreastfeed;
		if (!active || active.isPaused || !active.currentSideStartedAt) return '';
		return formatElapsedSince(active.currentSideStartedAt, now);
	});

	/** The Sleep tile's preformatted status — awake/asleep from the same completed-sleep
	 *  resolution `today-view-model.ts` uses for the hero, or the placeholder with no history.
	 *
	 *  Only the awake branch says "ago": it counts from a moment that has passed (the last sleep
	 *  ended), the way the Feed and Diaper tiles do. A running sleep's meta is a live duration of
	 *  something still happening, so it stays bare — same as the Feed tile's running-side timer. */
	const sleepTileStatus = $derived.by((): TileStatus => {
		if (activeSleepStartedAt) {
			return {
				value: t().today.tiles.asleep,
				meta: formatElapsedSince(activeSleepStartedAt, now)
			};
		}
		if (today.awakeSince) {
			return { value: t().today.tiles.awake, meta: formatRelativeTime(today.awakeSince, now) };
		}
		return { value: t().today.tiles.placeholder };
	});

	/** The Feed tile's preformatted status — a running breastfeed's live side/timer takes priority
	 *  over the last *finished* feed, same precedence the old stat row used. Neither branch names
	 *  the method: `feedIconKind` below puts it in the tile's icon instead. */
	const feedTileStatus = $derived.by((): TileStatus => {
		const active = today.activeBreastfeed;
		if (active) {
			return {
				value: breastSideLabel(active.currentSide),
				meta: activeFeedElapsed || t().today.activeFeed.paused
			};
		}
		if (today.lastFeed) {
			return {
				value: formatFeedSummary(today.lastFeed.detail),
				meta: formatRelativeTime(today.lastFeed.at, now)
			};
		}
		return { value: t().today.tiles.placeholder };
	});

	/** Which method the Feed tile's icon names — that of the feed its value describes, so the two
	 *  always agree. With no feed history at all the tile is a bare entry point, and the bottle
	 *  glyph stands in as the neutral default. */
	const feedIconKind = $derived.by((): FeedDetail['kind'] => {
		if (today.activeBreastfeed) return 'breastfeed';
		return today.lastFeed?.detail.kind ?? 'bottle';
	});

	/** Today's totals for the summary card. Recomputed on the minute tick as well as on refetch,
	 *  because `buildDailyTotals` ticks a running sleep forward from the fetch to `now`. */
	const dailyTotals = $derived(buildDailyTotals(today.events, now, today.fetchedAt));

	/** The status tiles this household gets. A running sleep or breastfeed keeps its tile whatever
	 *  the toggles say — that tile is the only stop control on the screen (`enabledTileKinds`). */
	const tileKinds = $derived(
		enabledTileKinds(preferences, {
			sleep: !!activeSleepStartedAt,
			feed: !!today.activeBreastfeed
		})
	);

	/** The vitamin D tile's warning skin: true once today's dose is still untaken and the Stockholm
	 *  clock has reached the household's configured warning hour. `now` already re-ticks every 30s
	 *  below, which is what makes this appear within one tick with no new timer or fetch. Gated on
	 *  `loaded` so the placeholder view-model can't flash the warning on every cold start, and on
	 *  the preferences having arrived so it can't flash at the default hour either. */
	const vitaminDLate = $derived(isVitaminDLate(today.vitaminD, now, loaded, preferences));

	/** The vitamin D tile's "missed yesterday" note: true when today's dose is untaken, yesterday
	 *  logged something, and none of it was a vitamin D dose. `today.yesterdayEvents` is refetched
	 *  alongside today on every refresh, so no request is added for this either. */
	const vitaminDMissedYesterday = $derived(
		missedVitaminDYesterday(today.vitaminD, today.yesterdayEvents, today.yesterdayDate, preferences)
	);

	/** The summary card's rows, in the status tile row's order, carrying only the types that have
	 *  something logged today — a row of dashes says nothing the caregiver needed, and the card is
	 *  shorter without it. An empty list is what keeps the whole card down on a quiet morning,
	 *  where the empty card below speaks for the day instead.
	 *
	 *  Diapers are counted from `/today` rather than the event totals, which cover the timeline
	 *  only; the other two come from `dailyTotals` and so tick with `now`. */
	const summaryRows = $derived.by((): SummaryRow[] => {
		const summary = t().today.dailySummary;

		// Which rows qualify is `summaryRowKinds`' call (tracked *and* logged today); this only
		// formats them. Unlike the tiles there is no running-session exception — a tally is not a
		// control, so hiding one strands nobody.
		return summaryRowKinds(dailyTotals, today.diaperCounts, preferences).map((kind) => {
			if (kind === 'sleep') {
				return {
					kind,
					total: formatSleepTotal(dailyTotals.sleepMinutes),
					breakdown: summary.naps(dailyTotals.sleepCount)
				};
			}
			if (kind === 'feed') {
				return {
					kind,
					total: formatFeedTotal(dailyTotals),
					breakdown: summary.feeds(dailyTotals.feedCount)
				};
			}
			return {
				kind,
				total: String(today.diaperCounts.total),
				breakdown: formatDiaperBreakdown(today.diaperCounts)
			};
		});
	});

	/** The Diaper tile's preformatted status — time since the last change, the same "X ago" its Feed
	 *  sibling shows. Today's running count used to live here instead, but the summary card below
	 *  already carries it (`summaryRows`), and a tile is the wrong place to say a number twice.
	 *
	 *  `lastDiaper` is unbounded where `diaperCounts` is today-only (see `getToday`), so this still
	 *  reads correctly on a morning before the first change: last night's diaper with last night's
	 *  elapsed time, rather than a type floating over an empty meta. */
	const diaperTileStatus = $derived.by((): TileStatus => {
		if (!today.lastDiaper) return { value: t().today.tiles.placeholder };

		return {
			value: formatDiaperType(today.lastDiaper.diaperType, today.lastDiaper.size),
			meta: formatRelativeTime(today.lastDiaper.at, now)
		};
	});

	function handleAvatarClick() {
		goto(resolve('/settings'));
	}

	function handleChartsClick() {
		goto(resolve('/charts/weight'));
	}

	function handleDevelopmentClick() {
		goto(resolve('/development'));
	}

	// Marks are the server's, so they load alongside the rest of the screen rather than being
	// derived. An empty object is the honest default: every leap then derives from age, which is
	// what an unmarked baby looks like anyway, so a failed fetch degrades to the calendar rather
	// than to a blank card.
	let leapMarks: Partial<Record<number, LeapMark>> = $state({});

	$effect(() => {
		const babyId = baby?.id;
		if (!babyId || !preferences?.trackDevelopment) return;
		getLeapMarks(babyId)
			.then((marks) => {
				leapMarks = marks;
			})
			.catch(() => {
				// Deliberately silent: leaps are a secondary surface, and a caregiver opening the app
				// to log a feed should not meet an error banner about a reference calendar.
			});
	});

	// `$derived.by` rather than a bare `$derived` expression: `baby` and `preferences` are only ever
	// assigned inside callbacks, so at this point in the component body TypeScript still narrows
	// them to their `null` initialiser — and a truthy check against `null` narrows to `never`. A
	// function body resets that narrowing. The same applies on the leaps overview.
	const leapStates = $derived.by(() => {
		const current = baby;
		if (!current) return [];
		return buildLeapStates(
			leapOrigin(current.birthDate, current.dueDate),
			leapMarks,
			appDateString(now)
		);
	});

	// `trackDevelopment` gates the surface, not the data: switching it off hides the block and leaves
	// every recorded mark in place.
	const todayLeap = $derived.by(() =>
		preferences?.trackDevelopment ? cardLeap(leapStates) : null
	);

	// `now` reticks every 30s for the elapsed-time displays, but a calendar day is all the catalogue
	// cares about — so the note depends on the day string rather than the instant, and its 52 entries
	// are rebuilt when the date rolls over instead of twice a minute.
	const appToday = $derived(appDateString(now));

	// The week note, from the same origin as the leaps. Nothing is fetched for it — the catalogue
	// ships with the app, so this is pure arithmetic over data already here.
	const todayNote = $derived.by(() => {
		const current = baby;
		if (!current || !preferences?.trackDevelopment) return null;
		return currentNote(buildNoteStates(leapOrigin(current.birthDate, current.dueDate), appToday));
	});

	async function handleSleepAction() {
		if (!baby || sleepActionPending) return;
		sleepActionPending = true;
		sleepActionError = '';
		try {
			if (!activeSleepStartedAt) {
				const started = await startSleep(baby.id);
				activeSleepStartedAt = started.startTime;
				activeSleepEventId = started.id;
				// Brings the running sleep into the timeline, where tapping it opens the start-time
				// editor. The sleep has started either way, so a failed refetch is not reported as an
				// error on the tile.
				await refreshTodayAndTimeline().catch(() => {});
				return;
			}

			if (!activeSleepEventId) return;
			await stopSleep(activeSleepEventId);
			await refreshTodayAndTimeline();
		} catch (err) {
			sleepActionError = err instanceof Error ? err.message : String(err);
		} finally {
			sleepActionPending = false;
		}
	}

	function handleOpenActiveSleep() {
		goto(resolve('/log/sleep'));
	}

	function handleFeedAction() {
		goto(resolve(today.activeBreastfeed ? '/log/feed/breastfeed' : '/log/feed'));
	}

	function handleDiaperAction() {
		goto(resolve('/log/diaper'));
	}

	async function handleVitaminDAction(): Promise<void> {
		if (!baby || vitaminDActionPending) return;
		vitaminDActionPending = true;
		vitaminDActionError = '';
		const babyId = baby.id;
		// The 409/refresh orchestration lives in `logVitaminDWithRecovery` (unit-tested there) —
		// this route has no browser harness, so the conflict-then-failed-refresh path can't be
		// covered here directly.
		vitaminDActionError = await logVitaminDWithRecovery(
			() => logVitaminD(babyId),
			refreshTodayAndTimeline
		);
		vitaminDActionPending = false;
	}

	/** `Timeline` recognises the gesture; the route only decides what a completed long press
	 *  means — open the delete confirmation on that row, clearing any error from a previous try. */
	function handleEventLongPress(row: TimelineRowKey): void {
		deleteConfirmRow = row;
		deleteActionError = '';
	}

	/** Opens the matching Edit screen, prefilled from the cached response rather than refetched.
	 *  `Timeline` has already established that this was a tap and not a drag or a long press.
	 *  Vitamin D rows have no case below: they have no edit screen (the only correction path is
	 *  delete-and-relog), so a tap on one is silently a no-op — long-press deletion still works,
	 *  unaffected by this function. */
	function handleEventTap(eventId: string, kind: EventDetail['kind']): void {
		const event = eventsById[eventId];
		if (!event) return;

		if (kind === 'diaper' && event.detail.kind === 'diaper') {
			const query = new URLSearchParams({
				diaperType: event.detail.diaperType,
				size: event.detail.size ?? '',
				notes: event.notes ?? ''
			});
			const target = `${resolve('/log/diaper/[eventId]', { eventId })}?${query.toString()}`;
			goto(target);
			return;
		}

		if (kind === 'bottle' && event.detail.kind === 'bottle') {
			const query = new URLSearchParams({
				kind: event.detail.kind,
				amountMl: String(event.detail.amountMl),
				notes: event.notes ?? ''
			});
			const target = `${resolve('/log/feed/[eventId]', { eventId })}?${query.toString()}`;
			goto(target);
			return;
		}

		if (kind === 'breastfeed' && event.detail.kind === 'breastfeed') {
			if (event.detail.isActive) {
				goto(resolve('/log/feed/breastfeed'));
				return;
			}

			// The one edit screen that fetches its own event: a segment list is far too large to
			// round-trip through a query string. It needs a day to fetch, and every event is listed
			// under the Stockholm day of its start — so deriving the date here finds it even when the
			// tapped row is the copy of a midnight-crossing session listed under the later day.
			const query = new URLSearchParams({ date: appDateString(new Date(event.startTime)) });
			const target = `${resolve('/log/feed/breastfeed/[eventId]', { eventId })}?${query.toString()}`;
			goto(target);
			return;
		}

		if (kind === 'sleep' && event.detail.kind === 'sleep') {
			if (!event.endTime) {
				goto(resolve('/log/sleep'));
				return;
			}

			const query = new URLSearchParams({
				kind: event.detail.kind,
				startTime: event.startTime,
				endTime: event.endTime,
				notes: event.notes ?? ''
			});
			const target = `${resolve('/log/sleep/[eventId]', { eventId })}?${query.toString()}`;
			goto(target);
		}
	}

	function cancelDeleteConfirm(): void {
		deleteConfirmRow = null;
		deleteActionError = '';
	}

	async function confirmDeleteEvent(row: TimelineRowKey): Promise<void> {
		if (!baby || deletePendingRow) return;
		deletePendingRow = row;
		deleteActionError = '';
		try {
			await deleteEvent(row.eventId);
			deleteConfirmRow = null;
			await refreshTodayAndTimeline();
		} catch (err) {
			deleteActionError = err instanceof Error ? err.message : String(err);
		} finally {
			deletePendingRow = null;
		}
	}
</script>

<svelte:document onvisibilitychange={refreshIfStale} />
<svelte:window onpageshow={refreshIfRestored} />

{#if status === 'ready' && baby}
	<PullToRefresh onrefresh={refreshQuietly}>
		<div class="screen today">
			{#if !online}
				<OfflineBanner />
			{/if}

			<div class="header">
				<div>
					<div class="greeting">{greeting(now)}</div>
					<div class="baby-name">
						{baby.name}
						<span class="baby-age">{formatBabyAge(baby.birthDate, now)}</span>
					</div>
				</div>
				<div class="header-actions">
					{#if preferences?.trackDevelopment}
						<button
							class="charts-button"
							onclick={handleDevelopmentClick}
							aria-label={t().development.navAria}
						>
							<LeapIcon size={20} color="var(--color-text-secondary)" />
						</button>
					{/if}
					<button
						class="charts-button"
						onclick={handleChartsClick}
						aria-label={t().today.chartsAria}
					>
						<ChartsIcon size={20} color="var(--color-text-secondary)" />
					</button>
					<button
						class="avatar-button"
						onclick={handleAvatarClick}
						aria-label={t().today.accountAria}
					>
						<Avatar initial={baby.name[0]?.toUpperCase() ?? '?'} size={36} />
					</button>
				</div>
			</div>

			<!-- Directly under the name, above the action tiles: this is the answer to "what is
			     changing this week", which only works if it is the first thing after the baby's name.
			     At one line it can afford that position, which the 140px leap card it replaced could
			     not. It renders nothing at all when there is neither a note nor a leap. -->
			<DevelopmentCard note={todayNote} leap={todayLeap} onopen={handleDevelopmentClick} />

			<!-- Heroes: running sessions only. The awake/last-sleep state that used to render here now
			     lives in the Sleep tile below, which also owns the elapsed-time display (accepted
			     duplication while a session is running — see the spec's open questions). Sleep and
			     breastfeeding get the same treatment, per the design handoff; both can be running at
			     once, in which case both cards stack. -->
			{#if activeSleepStartedAt}
				<!-- Opens the running sleep screen, where its start time can be corrected. -->
				<button type="button" class="hero-card hero-button" onclick={handleOpenActiveSleep}>
					<span class="hero-row">
						<span class="hero-badge">
							<SleepIcon size={18} />
						</span>
						<span class="hero-text">
							<span class="hero-title">{t().log.sleep.activeTitle(baby.name)}</span>
							<span class="hero-subtitle">
								{t().log.sleep.startedAgo(formatElapsedSince(activeSleepStartedAt, now))}
							</span>
						</span>
						<span class="hero-chevron" aria-hidden="true">›</span>
					</span>
				</button>
			{/if}

			{#if today.activeBreastfeed}
				<!-- Opens the running breastfeed screen, same as the Feed tile does while it runs. -->
				<button type="button" class="hero-card hero-button" onclick={handleFeedAction}>
					<span class="hero-row">
						<span class="hero-badge">
							<BreastIcon size={18} />
						</span>
						<span class="hero-text">
							<span class="hero-title">{t().today.activeFeed.heroTitle(baby.name)}</span>
							<span class="hero-subtitle">
								{t().today.activeFeed.heroSubtitle(
									breastSideLabel(today.activeBreastfeed.currentSide),
									activeFeedElapsed || t().today.activeFeed.paused
								)}
							</span>
						</span>
						<span class="hero-chevron" aria-hidden="true">›</span>
					</span>
				</button>
			{/if}

			<TodayStatusPanel
				kinds={tileKinds}
				sleep={sleepTileStatus}
				feed={feedTileStatus}
				diaper={diaperTileStatus}
				sleepActive={!!activeSleepStartedAt}
				sleepPending={sleepActionPending}
				feedKind={feedIconKind}
				feedActive={!!today.activeBreastfeed}
				onSleepAction={handleSleepAction}
				onFeedAction={handleFeedAction}
				onDiaperAction={handleDiaperAction}
				vitaminD={today.vitaminD}
				vitaminDPending={vitaminDActionPending}
				vitaminDError={vitaminDActionError}
				onLogVitaminD={handleVitaminDAction}
				{vitaminDLate}
				{vitaminDMissedYesterday}
				{online}
			/>
			{#if sleepActionError}
				<p role="alert" class="error">{sleepActionError}</p>
			{/if}

			{#if summaryRows.length > 0}
				<TodaySummaryCard rows={summaryRows} />
			{/if}

			{#if layout.showEmptyCard}
				<div class="empty-card">
					<SleepIcon size={34} color="rgba(143,184,168,0.5)" />
					<div class="empty-title">{t().today.empty.title}</div>
					<div class="empty-subtitle">{t().today.empty.subtitle}</div>
				</div>
			{/if}

			<Timeline
				sections={layout.sections}
				{deleteConfirmRow}
				{deletePendingRow}
				onEventTap={handleEventTap}
				onEventLongPress={handleEventLongPress}
				onCancelDelete={cancelDeleteConfirm}
				onConfirmDelete={confirmDeleteEvent}
			/>
			{#if deleteActionError}
				<p role="alert" class="error">{deleteActionError}</p>
			{/if}
		</div>
	</PullToRefresh>
{/if}

<style>
	.today {
		padding: 24px 20px 40px;
		gap: 16px;
	}

	.header {
		display: flex;
		align-items: center;
		justify-content: space-between;
	}

	.greeting {
		font-size: 13px;
		color: var(--color-text-secondary);
		margin-bottom: 2px;
	}

	.baby-name {
		display: flex;
		align-items: baseline;
		gap: 8px;
		font-size: 20px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	/* Secondary weight and colour: the age rides along with the name rather than competing with it.
	   The whitespace between the two in the markup generates no flex item, so `gap` owns the
	   spacing. */
	.baby-age {
		font-size: 13px;
		font-weight: 500;
		color: var(--color-text-secondary);
	}

	.header-actions {
		display: flex;
		align-items: center;
		gap: 14px;
	}

	.avatar-button {
		background: none;
		border: none;
		padding: 0;
		cursor: pointer;
	}

	.charts-button {
		width: 36px;
		height: 36px;
		border-radius: var(--radius-pill);
		background: var(--color-sage-tint-bg);
		border: none;
		padding: 0;
		cursor: pointer;
		display: flex;
		align-items: center;
		justify-content: center;
		flex-shrink: 0;
	}

	.hero-card {
		background: var(--color-surface);
		border-radius: 28px;
		padding: 22px;
		display: flex;
		flex-direction: column;
		gap: 12px;
	}

	.hero-row {
		display: flex;
		align-items: center;
		gap: 12px;
	}

	.hero-badge {
		width: 40px;
		height: 40px;
		border-radius: 999px;
		background: rgba(143, 184, 168, 0.18);
		display: flex;
		align-items: center;
		justify-content: center;
		flex-shrink: 0;
	}

	.hero-title {
		font-size: 20px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.hero-subtitle {
		font-size: 14px;
		color: var(--color-text-secondary);
	}

	.hero-button {
		width: 100%;
		border: none;
		text-align: left;
		font-family: inherit;
		cursor: pointer;
	}

	.hero-text {
		flex: 1;
		min-width: 0;
	}

	.hero-title,
	.hero-subtitle {
		display: block;
	}

	.hero-chevron {
		font-size: 22px;
		color: var(--color-text-secondary);
	}

	.empty-card {
		background: var(--color-surface);
		border-radius: 28px;
		padding: 22px;
		display: flex;
		flex-direction: column;
		align-items: center;
		text-align: center;
		gap: 4px;
	}

	.empty-title {
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.empty-subtitle {
		font-size: 13.5px;
		color: var(--color-text-secondary);
	}

	.error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
