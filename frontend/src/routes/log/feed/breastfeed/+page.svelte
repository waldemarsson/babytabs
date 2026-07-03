<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import SavedConfirmation from '$lib/components/SavedConfirmation.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import {
		hasCompletedOnboarding,
		getActiveBaby,
		mock,
		startBreastfeed,
		switchBreastfeedSide,
		finishBreastfeed,
		type BreastSide,
		type BreastfeedSegment,
		type FinishBreastfeedResult
	} from '$lib/mock/state.svelte';
	import { formatDuration, formatTimer, sortedBreastSides } from '$lib/format';
	import { isOnline } from '$lib/online.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let now = $state(new Date());
	let saved: FinishBreastfeedResult | null = $state(null);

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
		const id = setInterval(() => (now = new Date()), 1000);
		return () => clearInterval(id);
	});

	const baby = $derived(getActiveBaby());
	const online = $derived(isOnline());
	const active = $derived(mock.today.activeBreastfeed);
	const step = $derived(saved ? 'saved' : active ? 'active' : 'side');

	function segmentMinutes(segment: BreastfeedSegment, nowMs: number): number {
		const endMs = segment.endedAt ? new Date(segment.endedAt).getTime() : nowMs;
		return (endMs - new Date(segment.startedAt).getTime()) / 60_000;
	}

	function sideLabel(side: BreastSide): string {
		return side === 'L' ? t().today.breast.left : t().today.breast.right;
	}

	const currentSegment = $derived(active?.segments[active.segments.length - 1] ?? null);
	const currentSideElapsedMs = $derived(
		currentSegment ? now.getTime() - new Date(currentSegment.startedAt).getTime() : 0
	);

	const sideTotals = $derived.by(() => {
		if (!active) return { left: 0, right: 0 };
		const nowMs = now.getTime();
		let left = 0;
		let right = 0;
		for (const segment of active.segments) {
			if (segment.side === 'L') left += segmentMinutes(segment, nowMs);
			else right += segmentMinutes(segment, nowMs);
		}
		return { left: Math.round(left), right: Math.round(right) };
	});

	const totalMinutes = $derived(sideTotals.left + sideTotals.right);

	const breakdown = $derived.by(() => {
		const [firstLabel, firstMinutes, , secondMinutes] = sortedBreastSides(
			sideTotals.left,
			sideTotals.right
		);
		const firstSide: BreastSide = firstLabel === t().today.breast.leftAbbr ? 'L' : 'R';
		const secondSide: BreastSide = firstSide === 'L' ? 'R' : 'L';
		return [
			{ side: firstSide, minutes: firstMinutes },
			{ side: secondSide, minutes: secondMinutes }
		];
	});

	function handleStart(side: BreastSide) {
		startBreastfeed(side);
	}

	function handleFinish() {
		saved = finishBreastfeed();
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen" class:saved-screen={step === 'saved'}>
		{#if step === 'side'}
			<div class="title">{t().log.breastfeed.sideTitle}</div>
			<div class="suggestion-banner">
				{t().log.breastfeed.suggestedStartBefore}<span class="emphasis"
					>{sideLabel(mock.today.suggestedBreastSide)}</span
				>
			</div>
			<div class="start-buttons">
				{#if mock.today.suggestedBreastSide === 'L'}
					<button class="start-btn primary" disabled={!online} onclick={() => handleStart('L')}>
						{t().log.breastfeed.startLeft}
					</button>
					<button class="start-btn" disabled={!online} onclick={() => handleStart('R')}>
						{t().log.breastfeed.startRight}
					</button>
				{:else}
					<button class="start-btn primary" disabled={!online} onclick={() => handleStart('R')}>
						{t().log.breastfeed.startRight}
					</button>
					<button class="start-btn" disabled={!online} onclick={() => handleStart('L')}>
						{t().log.breastfeed.startLeft}
					</button>
				{/if}
			</div>
		{:else if step === 'active' && currentSegment}
			<div class="title">{t().log.breastfeed.activeTitle}</div>
			<div class="subtitle">{t().log.breastfeed.total(formatDuration(totalMinutes * 60_000))}</div>

			<div class="current-side-card">
				<div class="current-side-label">{t().log.breastfeed.currentSideLabel}</div>
				<div class="current-side-value">
					{sideLabel(currentSegment.side)} · {formatTimer(currentSideElapsedMs)}
				</div>
			</div>

			<div class="breakdown-card">
				<div class="breakdown-title">{t().log.breastfeed.sessionTitle}</div>
				{#each breakdown as row (row.side)}
					<div class="breakdown-row">
						<span>{sideLabel(row.side)}</span>
						<span>{formatDuration(row.minutes * 60_000)}</span>
					</div>
				{/each}
			</div>

			<div class="spacer"></div>
			<div class="bottom-row">
				<button class="switch-btn" onclick={switchBreastfeedSide}>
					{t().log.breastfeed.switchTo(sideLabel(currentSegment.side === 'L' ? 'R' : 'L'))}
				</button>
				<Button disabled={!online} onclick={handleFinish}>{t().log.breastfeed.finish}</Button>
			</div>
		{:else if step === 'saved' && saved}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().log.breastfeed.savedTitle}
				subtitle={t().today.timeline.breastfeed(
					formatDuration(saved.durationMinutes * 60_000),
					...sortedBreastSides(saved.leftMinutes, saved.rightMinutes)
				)}
				onBackToToday={handleBackToToday}
			/>
		{/if}
	</div>
{/if}

<style>
	.screen {
		padding: 70px 22px 40px;
		gap: 16px;
	}

	.screen.saved-screen {
		padding: 0;
	}

	.title {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
	}

	.subtitle {
		font-size: 14px;
		color: var(--color-text-secondary);
		margin-top: -10px;
	}

	.suggestion-banner {
		background: var(--color-sage-tint-bg);
		border: 1px solid var(--color-sage-tint-border);
		border-radius: 18px;
		padding: 14px 16px;
		font-size: 14px;
		color: #d7d5d0;
	}

	.suggestion-banner .emphasis {
		font-weight: 800;
		color: var(--color-text-primary);
	}

	.start-buttons {
		display: flex;
		flex-direction: column;
		gap: 12px;
		margin-top: 4px;
	}

	.start-btn {
		background: var(--color-surface);
		border: none;
		border-radius: 20px;
		padding: 20px;
		text-align: center;
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
		cursor: pointer;
	}

	.start-btn.primary {
		background: var(--color-sage);
		color: var(--color-sage-text-on);
		font-weight: 800;
	}

	.start-btn:disabled {
		opacity: 0.5;
		cursor: default;
	}

	.current-side-card {
		background: var(--color-surface);
		border-radius: 24px;
		padding: 24px;
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 6px;
	}

	.current-side-label {
		font-size: 13px;
		color: var(--color-text-secondary);
	}

	.current-side-value {
		font-size: 30px;
		font-weight: 800;
		color: var(--color-text-primary);
	}

	.breakdown-card {
		background: var(--color-surface-alt);
		border-radius: 18px;
		padding: 14px 16px;
		display: flex;
		flex-direction: column;
		gap: 8px;
	}

	.breakdown-title {
		font-size: 12px;
		font-weight: 700;
		letter-spacing: 0.05em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	.breakdown-row {
		display: flex;
		justify-content: space-between;
		font-size: 14.5px;
		color: #e5e3df;
	}

	.spacer {
		flex: 1;
	}

	.bottom-row {
		display: flex;
		gap: 10px;
	}

	.bottom-row :global(button) {
		flex: 1;
	}

	.switch-btn {
		background: var(--color-surface-alt);
		border: none;
		border-radius: 999px;
		padding: 16px 0;
		text-align: center;
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
		cursor: pointer;
	}
</style>
