<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '$lib/components/Avatar.svelte';
	import OfflineBanner from '$lib/components/OfflineBanner.svelte';
	import PullToRefresh from '$lib/components/PullToRefresh.svelte';
	import QuickActionButton from '$lib/components/QuickActionButton.svelte';
	import Timeline from '$lib/components/Timeline.svelte';
	import SleepIcon from '$lib/components/icons/SleepIcon.svelte';
	import MoonIcon from '$lib/components/icons/MoonIcon.svelte';
	import BottleIcon from '$lib/components/icons/BottleIcon.svelte';
	import DiaperIcon from '$lib/components/icons/DiaperIcon.svelte';
	import GrowthIcon from '$lib/components/icons/GrowthIcon.svelte';
	import {
		formatClockTime,
		formatDiaperType,
		formatDuration,
		formatElapsedSince,
		formatFeedSummary,
		formatRelativeTime,
		greeting
	} from '$lib/format';
	import { invalidateMeCache } from '$lib/auth';
	import { requireOnboardedBaby } from '$lib/guard';
	import { invalidateHouseholdCache, type HouseholdBaby } from '$lib/households';
	import { deleteEvent, getEvents, getToday, type EventResponse } from '$lib/events';
	import {
		buildTodayViewModel,
		splitByLocalDay,
		toTodayScreenLayout,
		utcDatesForLocalDays,
		type TodayViewModel
	} from '$lib/today-view-model';
	import type { DiaperType, EventDetail } from '$lib/types';
	import { startSleep, stopSleep } from '$lib/sleep';
	import { isOnline } from '$lib/online.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let now = $state(new Date());
	let baby: HouseholdBaby | null = $state(null);
	let activeSleepEventId = $state<string | null>(null);
	let activeSleepStartedAt = $state<string | null>(null);
	let sleepActionPending = $state(false);
	let sleepActionError = $state('');
	let deleteConfirmEventId = $state<string | null>(null);
	let deletePendingEventId = $state<string | null>(null);
	let deleteActionError = $state('');
	let eventsById: Record<string, EventResponse> = $state({});

	function emptyToday(): TodayViewModel {
		return {
			awakeSince: null,
			activeBreastfeed: null,
			lastSleep: null,
			lastFeed: null,
			lastDiaper: null,
			diaperCounts: { total: 0, pee: 0, poop: 0, nothing: 0 },
			events: [],
			yesterdayEvents: []
		};
	}

	let today: TodayViewModel = $state(emptyToday());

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

			refreshQuietly();
		});
	});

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
		// Read once, so the fetch window and the split that buckets its results can't straddle a
		// local midnight. Deliberately not the `now` $state: this runs from an $effect, and reading
		// a rune here would make the refresh a dependency of the minute-tick.
		const at = new Date();
		// Yesterday is fetched alongside today so the timeline still has something to show in the
		// small hours; it rides the same round trip rather than lazy-loading on scroll. Three
		// `/events` calls, not two — see `utcDatesForLocalDays`. Nested `Promise.all` rather than one
		// flat spread so the outer result stays a typed tuple.
		const [todayResponse, eventPages] = await Promise.all([
			getToday(babyId),
			Promise.all(utcDatesForLocalDays(at, 2).map((date) => getEvents(babyId, date)))
		]);
		const allEvents = eventPages.flat();
		const { todayEvents, yesterdayEvents } = splitByLocalDay(allEvents, at);
		// Keyed off everything fetched, not just the two rendered days: cheap, and it keeps the map
		// aligned with whatever the timeline can reach.
		eventsById = Object.fromEntries(allEvents.map((event) => [event.id, event]));
		today = buildTodayViewModel(todayResponse, todayEvents, yesterdayEvents);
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
		await refreshTodayAndTimeline();
	}

	/** `refresh()` for the triggers that fire on their own (mount, resume, pull) rather than from a
	 *  user action with its own error slot: a transient network failure leaves the last-known data
	 *  on screen instead of blanking it or throwing an error banner over it. */
	function refreshQuietly(): Promise<void> {
		return refresh().catch(() => {});
	}

	$effect(() => {
		const refreshIfStale = () => {
			if (document.visibilityState !== 'visible') return;
			if (Date.now() - lastFetchedAt <= RESUME_REFRESH_STALE_MS) return;
			// Re-anchor the relative-time labels too, otherwise "2h ago" stays up to one interval
			// tick behind on resume.
			now = new Date();
			refreshQuietly();
		};

		// `pageshow` also fires on a cold load — after the mount fetch is already in flight but
		// before it resolves, so an unguarded handler would wipe the identity caches the guard
		// had just populated and fire a duplicate Today/events pair. `persisted` is true only for
		// the bfcache restore this is here to catch.
		const refreshIfRestored = (event: PageTransitionEvent) => {
			if (event.persisted) refreshIfStale();
		};

		document.addEventListener('visibilitychange', refreshIfStale);
		window.addEventListener('pageshow', refreshIfRestored);
		return () => {
			document.removeEventListener('visibilitychange', refreshIfStale);
			window.removeEventListener('pageshow', refreshIfRestored);
		};
	});

	$effect(() => {
		const id = setInterval(() => (now = new Date()), 30_000);
		return () => clearInterval(id);
	});

	const online = $derived(isOnline());
	/** Which of the screen's three blocks appear. See `toTodayScreenLayout` for why the empty card
	 *  and the stat row answer to different day scopes. */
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

	function handleAvatarClick() {
		goto(resolve('/settings'));
	}

	function handleGrowthClick() {
		goto(resolve('/growth'));
	}

	async function handleSleepAction() {
		if (!baby || sleepActionPending) return;
		sleepActionPending = true;
		sleepActionError = '';
		try {
			if (!activeSleepStartedAt) {
				const started = await startSleep(baby.id);
				activeSleepStartedAt = started.startTime;
				activeSleepEventId = started.id;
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

	function handleFeedAction() {
		goto(resolve(today.activeBreastfeed ? '/log/feed/breastfeed' : '/log/feed'));
	}

	function handleDiaperAction() {
		goto(resolve('/log/diaper'));
	}

	/** `Timeline` recognises the gesture; the route only decides what a completed long press
	 *  means — open the delete confirmation on that row, clearing any error from a previous try. */
	function handleEventLongPress(eventId: string): void {
		deleteConfirmEventId = eventId;
		deleteActionError = '';
	}

	function diaperTypeToFlags(diaperType: DiaperType): { pee: boolean; poop: boolean } {
		switch (diaperType) {
			case 'pee':
				return { pee: true, poop: false };
			case 'poop':
				return { pee: false, poop: true };
			case 'both':
				return { pee: true, poop: true };
			case 'nothing':
				return { pee: false, poop: false };
		}
	}

	/** Opens the matching Edit screen, prefilled from the cached response rather than refetched.
	 *  `Timeline` has already established that this was a tap and not a drag or a long press. */
	function handleEventTap(eventId: string, kind: EventDetail['kind']): void {
		const event = eventsById[eventId];
		if (!event) return;

		if (kind === 'diaper' && event.detail.kind === 'diaper') {
			const { pee, poop } = diaperTypeToFlags(event.detail.diaperType);
			const query = new URLSearchParams({
				pee: String(pee),
				poop: String(poop),
				notes: event.notes ?? ''
			});
			goto(resolve(`/log/diaper/${eventId}?${query.toString()}`));
			return;
		}

		if (kind === 'bottle' && event.detail.kind === 'bottle') {
			const query = new URLSearchParams({
				kind: event.detail.kind,
				amountMl: String(event.detail.amountMl),
				notes: event.notes ?? ''
			});
			goto(resolve(`/log/feed/${eventId}?${query.toString()}`));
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
			goto(resolve(`/log/sleep/${eventId}?${query.toString()}`));
		}
	}

	function cancelDeleteConfirm(): void {
		deleteConfirmEventId = null;
		deleteActionError = '';
	}

	async function confirmDeleteEvent(eventId: string): Promise<void> {
		if (!baby || deletePendingEventId) return;
		deletePendingEventId = eventId;
		deleteActionError = '';
		try {
			await deleteEvent(eventId);
			deleteConfirmEventId = null;
			await refreshTodayAndTimeline();
		} catch (err) {
			deleteActionError = err instanceof Error ? err.message : String(err);
		} finally {
			deletePendingEventId = null;
		}
	}
</script>

{#if status === 'ready' && baby}
	<PullToRefresh onrefresh={refreshQuietly}>
		<div class="screen today">
			{#if !online}
				<OfflineBanner />
			{/if}

			<div class="header">
				<div>
					<div class="greeting">{greeting(now)}</div>
					<div class="baby-name">{baby.name}</div>
				</div>
				<div class="header-actions">
					<button
						class="growth-button"
						onclick={handleGrowthClick}
						aria-label={t().today.growthAria}
					>
						<GrowthIcon size={20} color="var(--color-text-secondary)" />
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

			{#if activeSleepStartedAt}
				<div class="hero-card">
					<div class="hero-row">
						<div class="hero-badge">
							<SleepIcon size={18} />
						</div>
						<div>
							<div class="hero-title">{t().log.sleep.activeTitle(baby.name)}</div>
							<div class="hero-subtitle">
								{t().log.sleep.startedAgo(formatElapsedSince(activeSleepStartedAt, now))}
							</div>
						</div>
					</div>
				</div>
			{:else if today.awakeSince}
				<div class="hero-card">
					<div class="hero-row">
						<div class="hero-badge">
							<SleepIcon size={18} />
						</div>
						<div>
							<div class="hero-title">{t().today.hero.awakeTitle(baby.name)}</div>
							<div class="hero-subtitle">
								{t().today.hero.awakeSubtitle(formatElapsedSince(today.awakeSince, now))}
							</div>
						</div>
					</div>
					{#if today.lastSleep}
						<div class="hero-divider"></div>
						<div class="hero-meta">
							<span class="muted">{t().today.hero.lastSleepLabel}</span>
							<span class="emphasis">
								{t().today.hero.lastSleepSummary(
									formatDuration(today.lastSleep.durationMinutes * 60_000),
									formatClockTime(today.lastSleep.endedAt)
								)}
							</span>
						</div>
					{/if}
				</div>
			{/if}

			<div class="quick-actions">
				<QuickActionButton
					label={activeSleepStartedAt ? t().log.sleep.stop : t().today.actions.startSleep}
					primary={online || !!activeSleepStartedAt}
					disabled={!online && !activeSleepStartedAt}
					pending={sleepActionPending}
					onclick={handleSleepAction}
				>
					{#snippet icon()}
						<MoonIcon
							size={18}
							color={online || activeSleepStartedAt
								? 'var(--color-sage-text-on)'
								: 'var(--color-text-secondary)'}
						/>
					{/snippet}
				</QuickActionButton>
				<QuickActionButton label={t().today.actions.feed} onclick={handleFeedAction}>
					{#snippet icon()}
						<BottleIcon size={18} />
					{/snippet}
				</QuickActionButton>
				<QuickActionButton label={t().today.actions.diaper} onclick={handleDiaperAction}>
					{#snippet icon()}
						<DiaperIcon size={18} />
					{/snippet}
				</QuickActionButton>
			</div>
			{#if sleepActionError}
				<p role="alert" class="error">{sleepActionError}</p>
			{/if}

			<!-- A running session is current by definition, so it shows even on a day with no logged
			     events yet — which is what a feed started before midnight looks like after it. -->
			{#if layout.showStats}
				<div class="stat-row">
					{#if today.activeBreastfeed}
						<div class="stat-card active-feed" class:paused={today.activeBreastfeed.isPaused}>
							<div class="stat-label">{t().today.activeFeed.label}</div>
							<div class="stat-value">
								{t().today.activeFeed.summary(breastSideLabel(today.activeBreastfeed.currentSide))}
							</div>
							<div class="stat-time">
								{activeFeedElapsed || t().today.activeFeed.paused}
							</div>
						</div>
					{:else if today.lastFeed}
						<div class="stat-card">
							<div class="stat-label">{t().today.stats.lastFeedLabel}</div>
							<div class="stat-value">{formatFeedSummary(today.lastFeed.detail)}</div>
							<div class="stat-time">{formatRelativeTime(today.lastFeed.at, now)}</div>
						</div>
					{/if}
					{#if today.lastDiaper}
						<div class="stat-card">
							<div class="stat-label">{t().today.stats.lastDiaperLabel}</div>
							<div class="stat-value">{formatDiaperType(today.lastDiaper.diaperType)}</div>
							<div class="stat-time">{formatRelativeTime(today.lastDiaper.at, now)}</div>
						</div>
					{/if}
				</div>
			{/if}

			<!-- `total` counts today's diapers only, so a non-zero tally already implies events today. -->
			{#if today.diaperCounts.total > 0}
				<div class="diaper-summary-card">
					<div class="diaper-summary-heading">{t().today.diaperSummary.heading}</div>
					<div class="diaper-summary-stats">
						<span class="diaper-summary-total"
							>{t().today.diaperSummary.total(today.diaperCounts.total)}</span
						>
						<span class="diaper-summary-detail"
							>{t().today.diaperSummary.pee(today.diaperCounts.pee)}</span
						>
						<span class="diaper-summary-detail"
							>{t().today.diaperSummary.poop(today.diaperCounts.poop)}</span
						>
						<span class="diaper-summary-detail"
							>{t().today.diaperSummary.nothing(today.diaperCounts.nothing)}</span
						>
					</div>
				</div>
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
				{deleteConfirmEventId}
				{deletePendingEventId}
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
		padding: 60px 20px 40px;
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
		font-size: 20px;
		font-weight: 700;
		color: var(--color-text-primary);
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

	.growth-button {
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

	.hero-divider {
		height: 1px;
		background: rgba(255, 255, 255, 0.08);
	}

	.hero-meta {
		display: flex;
		justify-content: space-between;
		font-size: 13px;
	}

	.hero-meta .muted {
		color: var(--color-text-tertiary);
	}

	.hero-meta .emphasis {
		color: #d7d5d0;
	}

	.stat-row {
		display: flex;
		gap: 12px;
	}

	.stat-card {
		flex: 1;
		background: var(--color-surface-alt);
		border-radius: 20px;
		padding: 15px;
		display: flex;
		flex-direction: column;
		gap: 5px;
	}

	/* Carries the peach tint the active-session pill used to own, so a running feed still reads as
	   "happening now" rather than as just another finished-event card. The border is inside the
	   card's box (global `box-sizing: border-box`), so it doesn't shift its neighbour's width. */
	.stat-card.active-feed {
		background: var(--color-peach-tint-bg);
		border: 1px solid var(--color-peach-tint-border);
	}

	.stat-card.active-feed .stat-label {
		color: var(--color-peach);
	}

	.stat-card.active-feed.paused {
		opacity: 0.75;
	}

	.stat-label {
		font-size: 10.5px;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	.stat-value {
		font-size: 15px;
		font-weight: 600;
		color: var(--color-text-primary);
	}

	.stat-time {
		font-size: 12.5px;
		color: var(--color-text-secondary);
	}

	.diaper-summary-card {
		background: var(--color-surface-alt);
		border-radius: 20px;
		padding: 15px;
		display: flex;
		flex-direction: column;
		gap: 8px;
	}

	.diaper-summary-heading {
		font-size: 10.5px;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	.diaper-summary-stats {
		display: flex;
		gap: 14px;
		flex-wrap: wrap;
	}

	.diaper-summary-total {
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.diaper-summary-detail {
		font-size: 13px;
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

	.quick-actions {
		display: grid;
		grid-template-columns: repeat(3, 1fr);
		gap: 10px;
	}

	.error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
