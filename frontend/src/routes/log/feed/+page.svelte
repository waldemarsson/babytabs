<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import BreastStartButtons from '#lib/components/BreastStartButtons.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import BottleIcon from '#lib/components/icons/BottleIcon.svelte';
	import {
		stashStartedSession,
		startBreastfeed,
		takeStartedSession,
		type BreastSide
	} from '#lib/breastfeed.js';
	import { getToday } from '#lib/events.js';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import type { HouseholdBaby } from '#lib/households.js';
	import { isOnline } from '#lib/online.svelte.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let suggestedSide: BreastSide = $state('left');
	let startingSide: BreastSide | null = $state(null);
	let startPending = $state(false);
	let errorMessage = $state('');

	$effect(() => {
		requireOnboardedBaby().then(async (result) => {
			if (!result) return;
			baby = result;

			try {
				const today = await getToday(result.id);
				if (today.lastFeed?.kind === 'breastfeed' && today.lastFeed.isActive) {
					goto(resolve('/log/feed/breastfeed'));
					return;
				}
				// Same response the redirect check reads, so the inline start buttons cost no extra
				// request — that's what makes starting a feed two taps instead of three.
				suggestedSide = today.suggestedNextBreastSide ?? 'left';
			} catch {
				goto(resolve('/login'));
				return;
			}
			status = 'ready';
		});
	});

	const online = $derived(isOnline());

	async function handleStart(side: BreastSide) {
		if (!baby || startPending) return;
		startPending = true;
		startingSide = side;
		errorMessage = '';
		try {
			stashStartedSession(await startBreastfeed(baby.id, side));
			// Deliberately still pending across the navigation, so the buttons can't fire twice while
			// it's in flight — but a failed `goto` has to hand control back rather than leave the
			// screen disabled with nothing said.
			await goto(resolve('/log/feed/breastfeed'));
		} catch (err) {
			// Drop the hand-off: we're staying on this screen, and by the time the user leaves it the
			// stashed session may no longer be the live one.
			takeStartedSession();
			errorMessage = err instanceof Error ? err.message : String(err);
			startPending = false;
			startingSide = null;
		}
	}

	function handleBack() {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen">
		<PageHeader
			title={t().log.feed.title}
			context={t().log.nowContext(baby.name)}
			onback={handleBack}
		/>
		<BreastStartButtons
			{suggestedSide}
			{startingSide}
			disabled={!online || startPending}
			onstart={handleStart}
		/>
		{#if errorMessage}
			<p role="alert" class="error">{errorMessage}</p>
		{/if}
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
		padding: 24px 22px 40px;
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

	.option-title {
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.option-subtitle {
		font-size: 13px;
		color: var(--color-text-secondary);
	}

	.error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
