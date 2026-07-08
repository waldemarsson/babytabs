<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import LogScreenHeader from '$lib/components/LogScreenHeader.svelte';
	import SavedConfirmation from '$lib/components/SavedConfirmation.svelte';
	import Spinner from '$lib/components/Spinner.svelte';
	import {
		startBreastfeed,
		switchBreastfeedSide,
		finishBreastfeed,
		type BreastSessionResponse,
		type BreastSide
	} from '$lib/breastfeed';
	import { getToday } from '$lib/events';
	import { requireOnboardedBaby } from '$lib/guard';
	import type { HouseholdBaby } from '$lib/households';
	import { formatDuration, formatTimer, sortedBreastSides } from '$lib/format';
	import { isOnline } from '$lib/online.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';
	type Step = 'side' | 'active' | 'saved';
	type SavedBreastfeed = { durationMinutes: number; leftMinutes: number; rightMinutes: number };

	let status: Status = $state('loading');
	let now = $state(new Date());
	let baby: HouseholdBaby | null = $state(null);
	let suggestedSide: BreastSide = $state('left');
	let session = $state<BreastSessionResponse | null>(null);
	let saved = $state<SavedBreastfeed | null>(null);
	let errorMessage = $state('');
	let startingSide: BreastSide | null = $state(null);
	let startPending = $state(false);
	let switchPending = $state(false);
	let finishPending = $state(false);

	$effect(() => {
		requireOnboardedBaby().then(async (result) => {
			if (!result) return;
			baby = result;

			try {
				const today = await getToday(result.id);
				suggestedSide = today.suggestedNextBreastSide ?? 'left';
				if (
					today.lastFeed?.kind === 'breastfeed' &&
					today.lastFeed.isActive &&
					today.lastFeed.eventId &&
					today.lastFeed.currentSide &&
					today.lastFeed.currentSideStartedAt
				) {
					session = {
						eventId: today.lastFeed.eventId,
						isActive: today.lastFeed.isActive,
						leftMinutes: today.lastFeed.leftMinutes,
						rightMinutes: today.lastFeed.rightMinutes,
						currentSide: today.lastFeed.currentSide,
						currentSideStartedAt: today.lastFeed.currentSideStartedAt
					};
				}
			} catch {
				goto(resolve('/login'));
				return;
			}
			status = 'ready';
		});
	});

	$effect(() => {
		const id = setInterval(() => (now = new Date()), 1000);
		return () => clearInterval(id);
	});

	const online = $derived(isOnline());
	const step = $derived.by<Step>(() => (saved ? 'saved' : session ? 'active' : 'side'));

	function sideLabel(side: BreastSide): string {
		return side === 'left' ? t().today.breast.left : t().today.breast.right;
	}

	const currentSideElapsedMs = $derived(
		session?.currentSideStartedAt
			? now.getTime() - new Date(session.currentSideStartedAt).getTime()
			: 0
	);

	const sideTotals = $derived.by(() => {
		if (!session) return { left: 0, right: 0 };
		const activeMinutes = Math.round(currentSideElapsedMs / 60_000);
		let left = session.leftMinutes;
		let right = session.rightMinutes;

		if (session.currentSide === 'left') {
			left += activeMinutes;
		} else if (session.currentSide === 'right') {
			right += activeMinutes;
		}
		return { left, right };
	});

	const totalMinutes = $derived(sideTotals.left + sideTotals.right);

	const breakdown = $derived.by(() => {
		const [firstLabel, firstMinutes, , secondMinutes] = sortedBreastSides(
			sideTotals.left,
			sideTotals.right
		);
		const firstSide: BreastSide = firstLabel === t().today.breast.leftAbbr ? 'left' : 'right';
		const secondSide: BreastSide = firstSide === 'left' ? 'right' : 'left';
		return [
			{ side: firstSide, minutes: firstMinutes },
			{ side: secondSide, minutes: secondMinutes }
		];
	});

	async function handleStart(side: BreastSide) {
		if (!baby || startPending) return;
		startPending = true;
		startingSide = side;
		errorMessage = '';
		try {
			session = await startBreastfeed(baby.id, side);
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			startPending = false;
			startingSide = null;
		}
	}

	async function handleSwitch() {
		if (!session || switchPending) return;
		switchPending = true;
		errorMessage = '';
		try {
			session = await switchBreastfeedSide(session.eventId);
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			switchPending = false;
		}
	}

	async function handleFinish() {
		if (!session || finishPending) return;
		finishPending = true;
		errorMessage = '';
		try {
			const finished = await finishBreastfeed(session.eventId);
			if (finished.detail.kind !== 'breastfeed') return;
			saved = {
				durationMinutes: finished.detail.durationMinutes,
				leftMinutes: finished.detail.leftMinutes,
				rightMinutes: finished.detail.rightMinutes
			};
			session = null;
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			finishPending = false;
		}
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}

	function handleBack() {
		goto(resolve('/log/feed'));
	}

	$effect(() => {
		if (!saved) return;
		const id = setTimeout(handleBackToToday, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status === 'ready' && baby}
	<div class="screen" class:saved-screen={step === 'saved'}>
		{#if step === 'side'}
			<LogScreenHeader
				babyName={baby.name}
				title={t().log.breastfeed.sideTitle}
				onback={handleBack}
			/>
			<div class="suggestion-banner">
				{t().log.breastfeed.suggestedStartBefore}<span class="emphasis"
					>{sideLabel(suggestedSide)}</span
				>
			</div>
			<div class="start-buttons">
				{#if suggestedSide === 'left'}
					<button
						class="start-btn primary"
						disabled={!online || startPending}
						onclick={() => handleStart('left')}
					>
						<span class:sr-only={startingSide === 'left'}>{t().log.breastfeed.startLeft}</span>
						{#if startingSide === 'left'}
							<Spinner color="var(--color-sage-text-on)" />
						{/if}
					</button>
					<button
						class="start-btn"
						disabled={!online || startPending}
						onclick={() => handleStart('right')}
					>
						<span class:sr-only={startingSide === 'right'}>{t().log.breastfeed.startRight}</span>
						{#if startingSide === 'right'}
							<Spinner color="var(--color-text-primary)" />
						{/if}
					</button>
				{:else}
					<button
						class="start-btn primary"
						disabled={!online || startPending}
						onclick={() => handleStart('right')}
					>
						<span class:sr-only={startingSide === 'right'}>{t().log.breastfeed.startRight}</span>
						{#if startingSide === 'right'}
							<Spinner color="var(--color-sage-text-on)" />
						{/if}
					</button>
					<button
						class="start-btn"
						disabled={!online || startPending}
						onclick={() => handleStart('left')}
					>
						<span class:sr-only={startingSide === 'left'}>{t().log.breastfeed.startLeft}</span>
						{#if startingSide === 'left'}
							<Spinner color="var(--color-text-primary)" />
						{/if}
					</button>
				{/if}
			</div>
			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
		{:else if step === 'active' && session}
			<div class="title">{t().log.breastfeed.activeTitle}</div>
			<div class="subtitle">{t().log.breastfeed.total(formatDuration(totalMinutes * 60_000))}</div>

			<div class="current-side-card">
				<div class="current-side-label">{t().log.breastfeed.currentSideLabel}</div>
				<div class="current-side-value">
					{sideLabel(session.currentSide ?? 'left')} · {formatTimer(currentSideElapsedMs)}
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
				<button
					class="switch-btn"
					disabled={!online || switchPending || finishPending}
					onclick={handleSwitch}
				>
					<span class:sr-only={switchPending}>
						{t().log.breastfeed.switchTo(
							sideLabel(session.currentSide === 'left' ? 'right' : 'left')
						)}
					</span>
					{#if switchPending}
						<Spinner color="var(--color-text-primary)" />
					{/if}
				</button>
				<Button
					disabled={!online || switchPending || finishPending}
					pending={finishPending}
					onclick={handleFinish}
				>
					{t().log.breastfeed.finish}
				</Button>
			</div>
			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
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
		display: flex;
		align-items: center;
		justify-content: center;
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
		display: flex;
		align-items: center;
		justify-content: center;
		text-align: center;
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
		cursor: pointer;
	}

	.switch-btn:disabled {
		opacity: 0.6;
		cursor: default;
	}

	.error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
