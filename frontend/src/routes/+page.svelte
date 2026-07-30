<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '$lib/components/Avatar.svelte';
	import OfflineBanner from '$lib/components/OfflineBanner.svelte';
	import PullToRefresh from '$lib/components/PullToRefresh.svelte';
	import QuickActionButton from '$lib/components/QuickActionButton.svelte';
	import SleepIcon from '$lib/components/icons/SleepIcon.svelte';
	import MoonIcon from '$lib/components/icons/MoonIcon.svelte';
	import BottleIcon from '$lib/components/icons/BottleIcon.svelte';
	import DiaperIcon from '$lib/components/icons/DiaperIcon.svelte';
	import BreastIcon from '$lib/components/icons/BreastIcon.svelte';
	import GrowthIcon from '$lib/components/icons/GrowthIcon.svelte';
	import {
		formatClockTime,
		formatDiaperType,
		formatDuration,
		formatElapsedSince,
		formatEventDescription,
		formatEventTime,
		formatFeedSummary,
		formatRelativeTime,
		greeting
	} from '$lib/format';
	import { invalidateMeCache } from '$lib/auth';
	import { requireOnboardedBaby } from '$lib/guard';
	import { invalidateHouseholdCache, type HouseholdBaby } from '$lib/households';
	import { deleteEvent, getEvents, getToday, type EventResponse } from '$lib/events';
	import { buildTodayViewModel, type TodayViewModel } from '$lib/today-view-model';
	import type { DiaperType } from '$lib/types';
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
	let longPressTrackingEventId = $state<string | null>(null);
	let longPressTimer: ReturnType<typeof setTimeout> | null = null;
	let eventsById: Record<string, EventResponse> = $state({});
	const LONG_PRESS_MS = 500;
	// A scroll/flick often keeps the touch over the same row the whole gesture (touch pointer
	// events implicitly capture to their start element, so pointerleave never fires) — without
	// this, any small drag-to-scroll that starts on a row reads as a tap and opens Edit.
	const TAP_MOVE_TOLERANCE_PX = 10;
	let pointerStartX = 0;
	let pointerStartY = 0;

	function emptyToday(): TodayViewModel {
		return {
			awakeSince: null,
			activeBreastfeed: null,
			lastSleep: null,
			lastFeed: null,
			lastDiaper: null,
			diaperCounts: { total: 0, pee: 0, poop: 0, nothing: 0 },
			events: []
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

	/** UTC calendar date, matching the backend's day-boundary convention for `/events?date=`. */
	function todayUtcDateString(): string {
		return new Date().toISOString().slice(0, 10);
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
		const [todayResponse, events] = await Promise.all([
			getToday(baby.id),
			getEvents(baby.id, todayUtcDateString())
		]);
		eventsById = Object.fromEntries(events.map((event) => [event.id, event]));
		today = buildTodayViewModel(todayResponse, events);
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
	const hasEvents = $derived(today.events.length > 0);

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

	function eventIconBackground(kind: string): string {
		switch (kind) {
			case 'bottle':
			case 'breastfeed':
				return 'rgba(227,160,114,0.18)';
			case 'sleep':
				return 'rgba(143,184,168,0.18)';
			default:
				return 'rgba(255,255,255,0.08)';
		}
	}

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

	function clearLongPressTimer(): void {
		if (longPressTimer) {
			clearTimeout(longPressTimer);
			longPressTimer = null;
		}
	}

	function handleTimelineRowPointerDown(eventId: string, event: PointerEvent): void {
		if (deletePendingEventId || deleteConfirmEventId) return;
		clearLongPressTimer();
		longPressTrackingEventId = eventId;
		pointerStartX = event.clientX;
		pointerStartY = event.clientY;
		longPressTimer = setTimeout(() => {
			if (longPressTrackingEventId !== eventId) return;
			deleteConfirmEventId = eventId;
			deleteActionError = '';
			longPressTrackingEventId = null;
			longPressTimer = null;
		}, LONG_PRESS_MS);
	}

	function handleTimelineRowPointerMove(eventId: string, event: PointerEvent): void {
		if (longPressTrackingEventId !== eventId) return;
		const dx = event.clientX - pointerStartX;
		const dy = event.clientY - pointerStartY;
		if (Math.hypot(dx, dy) > TAP_MOVE_TOLERANCE_PX) cancelTimelineRowLongPress(eventId);
	}

	function cancelTimelineRowLongPress(eventId: string): void {
		if (longPressTrackingEventId !== eventId) return;
		longPressTrackingEventId = null;
		clearLongPressTimer();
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

	function handleTimelineRowPointerUp(eventId: string, kind: string): void {
		const wasTrackingLongPress = longPressTrackingEventId === eventId;
		cancelTimelineRowLongPress(eventId);
		if (!wasTrackingLongPress || deletePendingEventId || deleteConfirmEventId) return;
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

	$effect(() => {
		return () => clearLongPressTimer();
	});

	$effect(() => {
		const handlePointerDown = (event: PointerEvent) => {
			const activeDeleteId = deleteConfirmEventId;
			if (!activeDeleteId) return;
			const target = event.target;
			if (!(target instanceof Element)) return;
			const activeRow = document.querySelector(`[data-event-id="${activeDeleteId}"]`);
			if (activeRow instanceof Element && !activeRow.contains(target)) {
				cancelDeleteConfirm();
			}
		};

		window.addEventListener('pointerdown', handlePointerDown);
		return () => window.removeEventListener('pointerdown', handlePointerDown);
	});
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
			{#if hasEvents || today.activeBreastfeed}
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

			{#if !today.awakeSince && !hasEvents && !today.activeBreastfeed}
				<div class="empty-card">
					<SleepIcon size={34} color="rgba(143,184,168,0.5)" />
					<div class="empty-title">{t().today.empty.title}</div>
					<div class="empty-subtitle">{t().today.empty.subtitle}</div>
				</div>
			{/if}

			{#if hasEvents}
				<div class="timeline">
					<div class="timeline-header">
						<span class="timeline-title">{t().today.timeline.heading}</span>
						<span class="timeline-see-all">{t().today.timeline.seeAll}</span>
					</div>
					<div class="timeline-list">
						{#each today.events as event (event.id)}
							<div
								class="timeline-row"
								role="listitem"
								data-event-id={event.id}
								onpointerdown={(e) => handleTimelineRowPointerDown(event.id, e)}
								onpointermove={(e) => handleTimelineRowPointerMove(event.id, e)}
								onpointerup={() => handleTimelineRowPointerUp(event.id, event.detail.kind)}
								onpointerleave={() => cancelTimelineRowLongPress(event.id)}
								onpointercancel={() => cancelTimelineRowLongPress(event.id)}
							>
								<span class="timeline-time">{formatEventTime(event)}</span>
								<div
									class="timeline-icon"
									style:background={eventIconBackground(event.detail.kind)}
								>
									{#if event.detail.kind === 'sleep'}
										<SleepIcon size={14} />
									{:else if event.detail.kind === 'breastfeed'}
										<BreastIcon size={14} color="var(--color-peach)" />
									{:else if event.detail.kind === 'bottle'}
										<BottleIcon size={14} />
									{:else}
										<DiaperIcon size={14} />
									{/if}
								</div>
								{#if deleteConfirmEventId === event.id}
									<div class="timeline-confirm">
										<span class="timeline-confirm-label"
											>{t().today.timeline.confirmDeletePrompt}</span
										>
										<div class="timeline-confirm-actions">
											<button
												type="button"
												class="timeline-confirm-button"
												onclick={cancelDeleteConfirm}
												disabled={deletePendingEventId === event.id}
											>
												{t().today.timeline.cancelDelete}
											</button>
											<button
												type="button"
												class="timeline-confirm-button danger"
												onclick={() => confirmDeleteEvent(event.id)}
												disabled={deletePendingEventId === event.id}
											>
												{deletePendingEventId === event.id
													? t().today.timeline.deleting
													: t().today.timeline.confirmDelete}
											</button>
										</div>
									</div>
								{:else}
									<span class="timeline-description">{formatEventDescription(event.detail)}</span>
									<Avatar
										initial={event.loggedByInitial}
										size={22}
										background="#34383c"
										fontSize={10.5}
									/>
								{/if}
							</div>
						{/each}
					</div>
				</div>
			{/if}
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

	.timeline-header {
		display: flex;
		align-items: center;
		justify-content: space-between;
		margin-bottom: 10px;
	}

	.timeline-title {
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.timeline-see-all {
		font-size: 13px;
		font-weight: 600;
		color: var(--color-sage);
	}

	/* The grid lives here, on the list, so all rows share one set of column tracks and the time
	   column can size to its own content (`auto`) while staying aligned across rows. A per-row grid
	   would have to hard-code that width in px — and the right number depends on whether the
	   remote-loaded Inter or a system fallback is rendering. */
	/* The column gutter is declared here rather than on the row: in a subgridded axis the gutters
	   come from the parent grid, and whether a subgrid's own `gap` may override that is the one
	   part of the spec worth not betting on. Setting it on the parent is correct either way. */
	.timeline-list {
		display: grid;
		grid-template-columns: auto 26px minmax(0, 1fr) 22px;
		column-gap: 8px;
	}

	/* `subgrid` keeps the row a real box — border, padding and pointer handlers all still work —
	   while its columns come from the list above, so every row puts its start time and icon on the
	   same x regardless of how long each row's details text is. */
	.timeline-row {
		display: grid;
		grid-column: 1 / -1;
		grid-template-columns: subgrid;
		align-items: center;
		padding: 10px 0;
		border-bottom: 1px solid rgba(255, 255, 255, 0.06);
		user-select: none;
		-webkit-user-select: none;
		touch-action: manipulation;
	}

	.timeline-row:last-child {
		border-bottom: none;
	}

	/* Tabular figures keep the two clock times from shifting against each other as digits change,
	   so the `auto` column above doesn't resize as the timeline updates. */
	.timeline-time {
		font-size: 12.5px;
		color: var(--color-text-tertiary);
		font-variant-numeric: tabular-nums;
		white-space: nowrap;
	}

	.timeline-icon {
		width: 26px;
		height: 26px;
		border-radius: 999px;
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.timeline-description {
		font-size: 14.5px;
		color: #e5e3df;
		min-width: 0;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	/* Replaces the description and the avatar both, so it has to span their two columns — under
	   the grid an unspanned confirm block would squeeze into the description column alone. */
	.timeline-confirm {
		grid-column: 3 / -1;
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 10px;
	}

	.timeline-confirm-label {
		font-size: 13px;
		color: var(--color-text-secondary);
	}

	.timeline-confirm-actions {
		display: flex;
		gap: 8px;
	}

	.timeline-confirm-button {
		border: 1px solid rgba(255, 255, 255, 0.2);
		background: transparent;
		color: var(--color-text-primary);
		border-radius: var(--radius-pill);
		padding: 4px 10px;
		font-size: 12px;
		font-weight: 600;
		cursor: pointer;
	}

	.timeline-confirm-button:disabled {
		opacity: 0.6;
		cursor: default;
	}

	.timeline-confirm-button.danger {
		border-color: var(--color-danger);
		color: var(--color-danger);
	}

	.error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
