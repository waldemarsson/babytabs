<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import LogScreenHeader from '$lib/components/LogScreenHeader.svelte';
	import BreastIcon from '$lib/components/icons/BreastIcon.svelte';
	import BottleIcon from '$lib/components/icons/BottleIcon.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import { getToday } from '$lib/events';
	import { hasCompletedOnboarding, getActiveBaby } from '$lib/mock/state.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');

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
				if (today.lastFeed?.kind === 'breastfeed' && today.lastFeed.isActive) {
					goto(resolve('/log/feed/breastfeed'));
					return;
				}
				status = 'ready';
			})
			.catch(() => goto(resolve('/login')));
	});

	const baby = $derived(getActiveBaby());

	function handleBack() {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen">
		<LogScreenHeader babyName={baby.name} title={t().log.feed.title} onback={handleBack} />
		<button class="option bordered" onclick={() => goto(resolve('/log/feed/breastfeed'))}>
			<BreastIcon size={30} />
			<div>
				<div class="option-title">{t().log.feed.breastTitle}</div>
				<div class="option-subtitle">{t().log.feed.breastSubtitle}</div>
			</div>
		</button>
		<button class="option" onclick={() => goto(resolve('/log/feed/bottle'))}>
			<BottleIcon size={30} />
			<div>
				<div class="option-title">{t().log.feed.bottleTitle}</div>
				<div class="option-subtitle">{t().log.feed.bottleSubtitle}</div>
			</div>
		</button>
	</div>
{/if}

<style>
	.screen {
		padding: 70px 22px 40px;
		gap: 16px;
	}

	.option {
		background: var(--color-surface);
		border: none;
		border-radius: 22px;
		padding: 22px;
		display: flex;
		align-items: center;
		gap: 14px;
		cursor: pointer;
		text-align: left;
	}

	.option.bordered {
		border: 1.5px solid var(--color-sage);
	}

	.option-title {
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.option-subtitle {
		font-size: 13px;
		color: var(--color-text-secondary);
	}
</style>
