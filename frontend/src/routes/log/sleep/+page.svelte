<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import SavedConfirmation from '$lib/components/SavedConfirmation.svelte';
	import MoonIcon from '$lib/components/icons/MoonIcon.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import { getToday } from '$lib/events';
	import { hasCompletedOnboarding, getActiveBaby } from '$lib/mock/state.svelte';
	import { stopSleep } from '$lib/sleep';
	import { formatClockTime, formatDuration, formatElapsedSince } from '$lib/format';
	import { isOnline } from '$lib/online.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';
	type SavedSleep = { durationMinutes: number; startedAt: string; endedAt: string };

	let status: Status = $state('loading');
	let now = $state(new Date());
	let activeSleepEventId = $state<string | null>(null);
	let activeSleepStartedAt = $state<string | null>(null);
	let saved: SavedSleep | null = $state(null);
	let stopPending = $state(false);
	let errorMessage = $state('');

	$effect(() => {
		getMe()
			.then(async (result) => {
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
				const baby = getActiveBaby();
				if (!baby) {
					goto(resolve('/'));
					return;
				}

				const today = await getToday(baby.id);
				if (today.lastSleep?.isActive) {
					activeSleepEventId = today.lastSleep.eventId;
					activeSleepStartedAt = today.lastSleep.startedAt;
				}

				if (!activeSleepStartedAt && !saved) {
					goto(resolve('/'));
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
	const step = $derived(saved ? 'saved' : 'active');

	async function handleStop() {
		if (!activeSleepEventId || stopPending) return;
		stopPending = true;
		errorMessage = '';
		try {
			const stopped = await stopSleep(activeSleepEventId);
			activeSleepEventId = null;
			activeSleepStartedAt = null;
			if (stopped.detail.kind !== 'sleep' || !stopped.endTime) return;

			saved = {
				durationMinutes: stopped.detail.durationMinutes,
				startedAt: stopped.startTime,
				endedAt: stopped.endTime
			};
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			stopPending = false;
		}
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen" class:saved-screen={step === 'saved'}>
		{#if step === 'active' && activeSleepStartedAt}
			<div class="content">
				<div class="icon-outer">
					<div class="icon-inner">
						<MoonIcon size={30} color="var(--color-sage)" />
					</div>
				</div>
				<div class="text">
					<div class="title">{t().log.sleep.activeTitle(baby.name)}</div>
					<div class="subtitle">
						{t().log.sleep.startedAgo(formatElapsedSince(activeSleepStartedAt, now))}
					</div>
				</div>
			</div>
			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			<Button disabled={!online || stopPending} onclick={handleStop}>{t().log.sleep.stop}</Button>
		{:else if step === 'saved' && saved}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().log.sleep.savedTitle}
				subtitle={t().log.sleep.saved(
					formatDuration(saved.durationMinutes * 60_000),
					formatClockTime(saved.startedAt),
					formatClockTime(saved.endedAt)
				)}
				onBackToToday={handleBackToToday}
			/>
		{/if}
	</div>
{/if}

<style>
	.screen {
		padding: 60px 22px 40px;
	}

	.screen:not(.saved-screen) {
		display: flex;
		flex-direction: column;
	}

	.screen.saved-screen {
		padding: 0;
	}

	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		align-items: center;
		justify-content: center;
		gap: 16px;
	}

	.icon-outer {
		width: 96px;
		height: 96px;
		border-radius: 999px;
		background: rgba(143, 184, 168, 0.14);
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.icon-inner {
		width: 64px;
		height: 64px;
		border-radius: 999px;
		background: rgba(143, 184, 168, 0.22);
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.text {
		text-align: center;
	}

	.title {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin-bottom: 6px;
	}

	.subtitle {
		font-size: 15px;
		color: var(--color-text-secondary);
	}

	.error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
