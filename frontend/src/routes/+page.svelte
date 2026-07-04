<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '$lib/components/Avatar.svelte';
	import OfflineBanner from '$lib/components/OfflineBanner.svelte';
	import QuickActionButton from '$lib/components/QuickActionButton.svelte';
	import SleepIcon from '$lib/components/icons/SleepIcon.svelte';
	import MoonIcon from '$lib/components/icons/MoonIcon.svelte';
	import BottleIcon from '$lib/components/icons/BottleIcon.svelte';
	import DiaperIcon from '$lib/components/icons/DiaperIcon.svelte';
	import BreastIcon from '$lib/components/icons/BreastIcon.svelte';
	import {
		formatClockTime,
		formatDiaperType,
		formatDuration,
		formatElapsedSince,
		formatEventDescription,
		formatFeedSummary,
		formatRelativeTime,
		greeting
	} from '$lib/format';
	import { getMe, logout, needsOnboarding } from '$lib/auth';
	import { getCurrentHousehold, type HouseholdBaby } from '$lib/households';
	import { deleteEvent, getEvents, getToday, type EventResponse } from '$lib/events';
	import { mock, seedTodayFromServer, type DiaperType } from '$lib/mock/state.svelte';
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

	$effect(() => {
		getMe()
			.then((result) => {
				if (!result) {
					goto(resolve('/login'));
					return;
				}
				if (needsOnboarding(result)) {
					goto(resolve('/onboarding'));
					return;
				}

				getCurrentHousehold()
					.then((household) => {
						if (!household) {
							goto(resolve('/onboarding/household'));
							return;
						}
						if (household.babies.length === 0) {
							goto(resolve('/onboarding/baby'));
							return;
						}

						baby = household.babies[household.babies.length - 1] ?? null;
						status = 'ready';

						if (baby) {
							refreshTodayAndTimeline().catch(() => {
								// Real Today/timeline fetch failed (transient network/server error) —
								// leave existing mock state as-is rather than blanking the screen.
							});
						}
					})
					.catch(() => goto(resolve('/login')));
			})
			.catch(() => goto(resolve('/login')));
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

	async function refreshTodayAndTimeline(options?: { allowEmptyEvents?: boolean }): Promise<void> {
		if (!baby) return;
		const [todayResponse, events] = await Promise.all([
			getToday(baby.id),
			getEvents(baby.id, todayUtcDateString())
		]);
		eventsById = Object.fromEntries(events.map((event) => [event.id, event]));
		seedTodayFromServer(todayResponse, events, options);
		syncActiveSleepState(todayResponse);
	}

	$effect(() => {
		const id = setInterval(() => (now = new Date()), 30_000);
		return () => clearInterval(id);
	});

	const online = $derived(isOnline());
	const today = $derived(mock.today);
	const hasEvents = $derived(today.events.length > 0);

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

	// Temporary: Settings (where sign-out belongs per the design) isn't built yet, so the header
	// avatar doubles as sign-out until that screen exists.
	async function handleAvatarClick() {
		await logout();
		goto(resolve('/login'));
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
				goto(resolve('/log/sleep'));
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

	function handleTimelineRowPointerDown(eventId: string): void {
		if (deletePendingEventId || deleteConfirmEventId) return;
		clearLongPressTimer();
		longPressTrackingEventId = eventId;
		longPressTimer = setTimeout(() => {
			if (longPressTrackingEventId !== eventId) return;
			deleteConfirmEventId = eventId;
			deleteActionError = '';
			longPressTrackingEventId = null;
			longPressTimer = null;
		}, LONG_PRESS_MS);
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
			await refreshTodayAndTimeline({ allowEmptyEvents: true });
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
	<div class="screen today">
		{#if !online}
			<OfflineBanner />
		{/if}

		<div class="header">
			<div>
				<div class="greeting">{greeting(now)}</div>
				<div class="baby-name">{baby.name}</div>
			</div>
			<button class="avatar-button" onclick={handleAvatarClick} aria-label={t().today.accountAria}>
				<Avatar initial={baby.name[0]?.toUpperCase() ?? '?'} size={36} />
			</button>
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

		{#if hasEvents}
			<div class="stat-row">
				{#if today.lastFeed}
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

			<div class="breast-banner">
				<div>
					<div class="breast-label">{t().today.breast.suggestedLabel}</div>
					<div class="breast-value">
						{today.suggestedBreastSide === 'R' ? t().today.breast.right : t().today.breast.left}
					</div>
				</div>
				<div class="breast-toggle">
					<div class="side-chip" class:selected={today.suggestedBreastSide === 'L'}>
						{t().today.breast.leftAbbr}
					</div>
					<div class="side-chip" class:selected={today.suggestedBreastSide === 'R'}>
						{t().today.breast.rightAbbr}
					</div>
				</div>
			</div>
		{/if}

		{#if !today.awakeSince && !hasEvents}
			<div class="empty-card">
				<SleepIcon size={34} color="rgba(143,184,168,0.5)" />
				<div class="empty-title">{t().today.empty.title}</div>
				<div class="empty-subtitle">{t().today.empty.subtitle}</div>
			</div>
		{/if}

		<div class="quick-actions">
			<QuickActionButton
				label={activeSleepStartedAt ? t().log.sleep.stop : t().today.actions.startSleep}
				primary={online || !!activeSleepStartedAt}
				disabled={sleepActionPending || (!online && !activeSleepStartedAt)}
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
							onpointerdown={() => handleTimelineRowPointerDown(event.id)}
							onpointerup={() => handleTimelineRowPointerUp(event.id, event.detail.kind)}
							onpointerleave={() => cancelTimelineRowLongPress(event.id)}
							onpointercancel={() => cancelTimelineRowLongPress(event.id)}
						>
							<span class="timeline-time">{formatClockTime(event.at)}</span>
							<div class="timeline-icon" style:background={eventIconBackground(event.detail.kind)}>
								{#if event.detail.kind === 'sleep'}
									<SleepIcon size={12} />
								{:else if event.detail.kind === 'breastfeed'}
									<BreastIcon size={12} />
								{:else if event.detail.kind === 'bottle'}
									<BottleIcon size={12} />
								{:else}
									<DiaperIcon size={11} strokeWidth={1.8} />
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

	.avatar-button {
		background: none;
		border: none;
		padding: 0;
		cursor: pointer;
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

	.breast-banner {
		background: var(--color-sage-tint-bg);
		border: 1px solid var(--color-sage-tint-border);
		border-radius: 20px;
		padding: 15px 16px;
		display: flex;
		align-items: center;
		justify-content: space-between;
	}

	.breast-label {
		font-size: 12px;
		color: var(--color-text-secondary);
		margin-bottom: 2px;
	}

	.breast-value {
		font-size: 18px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.breast-toggle {
		display: flex;
		gap: 8px;
	}

	.side-chip {
		width: 34px;
		height: 34px;
		border-radius: 999px;
		border: 1.5px solid #565b60;
		display: flex;
		align-items: center;
		justify-content: center;
		color: var(--color-text-secondary);
		font-size: 13px;
		font-weight: 700;
	}

	.side-chip.selected {
		background: var(--color-sage);
		border-color: var(--color-sage);
		color: var(--color-sage-text-on);
		font-weight: 800;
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

	.timeline-list {
		display: flex;
		flex-direction: column;
	}

	.timeline-row {
		display: flex;
		align-items: center;
		gap: 12px;
		padding: 10px 0;
		border-bottom: 1px solid rgba(255, 255, 255, 0.06);
		user-select: none;
		-webkit-user-select: none;
		touch-action: manipulation;
	}

	.timeline-row:last-child {
		border-bottom: none;
	}

	.timeline-time {
		font-size: 12.5px;
		color: var(--color-text-tertiary);
		width: 42px;
		flex-shrink: 0;
	}

	.timeline-icon {
		width: 26px;
		height: 26px;
		border-radius: 999px;
		display: flex;
		align-items: center;
		justify-content: center;
		flex-shrink: 0;
	}

	.timeline-description {
		font-size: 14.5px;
		color: #e5e3df;
		flex: 1;
	}

	.timeline-confirm {
		flex: 1;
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
