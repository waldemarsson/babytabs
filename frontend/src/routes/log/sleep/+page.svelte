<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import SavedConfirmation from '$lib/components/SavedConfirmation.svelte';
	import MoonIcon from '$lib/components/icons/MoonIcon.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import {
		hasCompletedOnboarding,
		getActiveBaby,
		mock,
		stopSleep,
		type StopSleepResult
	} from '$lib/mock/state.svelte';
	import { formatClockTime, formatDuration, formatElapsedSince } from '$lib/format';
	import { isOnline } from '$lib/online.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let now = $state(new Date());
	let saved: StopSleepResult | null = $state(null);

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
				if (!mock.today.sleepingSince && !saved) {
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

	function handleStop() {
		saved = stopSleep();
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen" class:saved-screen={step === 'saved'}>
		{#if step === 'active' && mock.today.sleepingSince}
			<div class="content">
				<div class="icon-outer">
					<div class="icon-inner">
						<MoonIcon size={30} color="var(--color-sage)" />
					</div>
				</div>
				<div class="text">
					<div class="title">{t().log.sleep.activeTitle(baby.name)}</div>
					<div class="subtitle">
						{t().log.sleep.startedAgo(formatElapsedSince(mock.today.sleepingSince, now))}
					</div>
				</div>
			</div>
			<Button disabled={!online} onclick={handleStop}>{t().log.sleep.stop}</Button>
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
</style>
