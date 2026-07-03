<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '$lib/components/Avatar.svelte';
	import QuickActionButton from '$lib/components/QuickActionButton.svelte';
	import SleepIcon from '$lib/components/icons/SleepIcon.svelte';
	import MoonIcon from '$lib/components/icons/MoonIcon.svelte';
	import BottleIcon from '$lib/components/icons/BottleIcon.svelte';
	import DiaperIcon from '$lib/components/icons/DiaperIcon.svelte';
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
	import { mock, hasCompletedOnboarding, getActiveBaby } from '$lib/mock/state.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let now = $state(new Date());
	let online = $state(true);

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
				if (!hasCompletedOnboarding()) {
					goto(resolve('/onboarding/household'));
					return;
				}
				status = 'ready';
			})
			.catch(() => goto(resolve('/login')));
	});

	$effect(() => {
		const id = setInterval(() => (now = new Date()), 30_000);
		return () => clearInterval(id);
	});

	$effect(() => {
		online = navigator.onLine;
		const goOnline = () => (online = true);
		const goOffline = () => (online = false);
		window.addEventListener('online', goOnline);
		window.addEventListener('offline', goOffline);
		return () => {
			window.removeEventListener('online', goOnline);
			window.removeEventListener('offline', goOffline);
		};
	});

	const baby = $derived(getActiveBaby());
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
</script>

{#if status === 'ready' && baby}
	<div class="screen today">
		{#if !online}
			<div class="offline-banner">
				<svg width="16" height="16" viewBox="0 0 16 16">
					<path
						d="M1 5.5C4 2.5 12 2.5 15 5.5M3.5 8C5.5 6 10.5 6 12.5 8M6 10.5C7 9.5 9 9.5 10 10.5"
						stroke="var(--color-danger)"
						stroke-width="1.6"
						fill="none"
						stroke-linecap="round"
					/>
					<circle cx="8" cy="13" r="1.1" fill="var(--color-danger)" />
					<path d="M1 1l14 14" stroke="var(--color-danger)" stroke-width="1.6" />
				</svg>
				<span>{t().common.offlineBanner}</span>
			</div>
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

		{#if hasEvents && today.awakeSince}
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
		{:else}
			<div class="empty-card">
				<SleepIcon size={34} color="rgba(143,184,168,0.5)" />
				<div class="empty-title">{t().today.empty.title}</div>
				<div class="empty-subtitle">{t().today.empty.subtitle}</div>
			</div>
		{/if}

		<div class="quick-actions">
			<QuickActionButton label={t().today.actions.startSleep} primary={online} disabled={!online}>
				{#snippet icon()}
					<MoonIcon
						size={18}
						color={online ? 'var(--color-sage-text-on)' : 'var(--color-text-secondary)'}
					/>
				{/snippet}
			</QuickActionButton>
			<QuickActionButton label={t().today.actions.feed}>
				{#snippet icon()}
					<BottleIcon size={18} />
				{/snippet}
			</QuickActionButton>
			<QuickActionButton label={t().today.actions.diaper}>
				{#snippet icon()}
					<DiaperIcon size={18} />
				{/snippet}
			</QuickActionButton>
		</div>

		{#if hasEvents}
			<div class="timeline">
				<div class="timeline-header">
					<span class="timeline-title">{t().today.timeline.heading}</span>
					<span class="timeline-see-all">{t().today.timeline.seeAll}</span>
				</div>
				<div class="timeline-list">
					{#each today.events as event (event.id)}
						<div class="timeline-row">
							<span class="timeline-time">{formatClockTime(event.at)}</span>
							<div class="timeline-icon" style:background={eventIconBackground(event.detail.kind)}>
								{#if event.detail.kind === 'sleep'}
									<SleepIcon size={12} />
								{:else if event.detail.kind === 'bottle' || event.detail.kind === 'breastfeed'}
									<BottleIcon size={12} />
								{:else}
									<DiaperIcon size={11} strokeWidth={1.8} />
								{/if}
							</div>
							<span class="timeline-description">{formatEventDescription(event.detail)}</span>
							<Avatar
								initial={event.loggedByInitial}
								size={22}
								background="#34383c"
								fontSize={10.5}
							/>
						</div>
					{/each}
				</div>
			</div>
		{/if}
	</div>
{/if}

<style>
	.today {
		padding: 60px 20px 40px;
		gap: 16px;
	}

	.offline-banner {
		background: rgba(201, 119, 107, 0.14);
		border: 1px solid rgba(201, 119, 107, 0.35);
		border-radius: 16px;
		padding: 12px 14px;
		display: flex;
		align-items: center;
		gap: 10px;
	}

	.offline-banner span {
		font-size: 12.5px;
		color: #e0b3ac;
		line-height: 1.4;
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
</style>
