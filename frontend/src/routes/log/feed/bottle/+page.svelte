<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import LogScreenHeader from '$lib/components/LogScreenHeader.svelte';
	import SavedConfirmation from '$lib/components/SavedConfirmation.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import {
		hasCompletedOnboarding,
		getActiveBaby,
		logBottle,
		undoLastEvent
	} from '$lib/mock/state.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';

	const PRESET_AMOUNTS = [30, 60, 90, 120];

	let status: Status = $state('loading');
	let selectedAmount: number | null = $state(null);
	let customOpen = $state(false);
	let customAmount = $state('');
	let savedAmount: number | null = $state(null);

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

	const baby = $derived(getActiveBaby());
	const parsedCustomAmount = $derived(
		customOpen && customAmount.trim() !== '' ? Number(customAmount) : null
	);
	const amountToSave = $derived(
		parsedCustomAmount !== null && parsedCustomAmount > 0 ? parsedCustomAmount : selectedAmount
	);

	function selectPreset(amount: number) {
		selectedAmount = amount;
		customOpen = false;
		customAmount = '';
	}

	function openCustom() {
		customOpen = true;
		selectedAmount = null;
	}

	function handleSave() {
		if (!amountToSave) return;
		logBottle(amountToSave);
		savedAmount = amountToSave;
	}

	function handleUndo() {
		undoLastEvent();
		goto(resolve('/'));
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}

	function handleBack() {
		goto(resolve('/log/feed'));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen" class:saved-screen={savedAmount}>
		{#if savedAmount}
			<SavedConfirmation
				accentColor="var(--color-peach)"
				tintBackground="rgba(227,160,114,0.18)"
				title={t().log.bottle.savedTitle}
				subtitle={t().log.bottle.saved(savedAmount)}
				secondaryAction={{ label: t().common.undo, onclick: handleUndo }}
				onBackToToday={handleBackToToday}
			/>
		{:else}
			<LogScreenHeader babyName={baby.name} title={t().log.bottle.title} onback={handleBack} />
			<div class="grid">
				{#each PRESET_AMOUNTS as amount (amount)}
					<button
						class="tile"
						class:selected={selectedAmount === amount}
						onclick={() => selectPreset(amount)}
					>
						{amount} ml
					</button>
				{/each}
			</div>
			{#if customOpen}
				<label class="custom-field">
					<span class="custom-label">{t().log.bottle.customAmountLabel}</span>
					<input type="number" min="0" inputmode="numeric" bind:value={customAmount} />
				</label>
			{:else}
				<button class="custom-amount" onclick={openCustom}>
					{t().log.bottle.customAmount}
				</button>
			{/if}
			<div class="spacer"></div>
			<Button disabled={!amountToSave} onclick={handleSave}>{t().common.save}</Button>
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

	.grid {
		display: grid;
		grid-template-columns: 1fr 1fr;
		gap: 12px;
	}

	.tile {
		background: var(--color-surface);
		border: none;
		border-radius: 20px;
		padding: 18px 0;
		text-align: center;
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
		cursor: pointer;
	}

	.tile.selected {
		background: var(--color-peach);
		color: var(--color-peach-text-on);
		font-weight: 800;
	}

	.custom-amount {
		background: var(--color-surface);
		border: none;
		border-radius: 20px;
		padding: 16px;
		text-align: center;
		font-size: 15px;
		font-weight: 600;
		color: var(--color-text-secondary);
		cursor: pointer;
	}

	.custom-field {
		display: flex;
		flex-direction: column;
		gap: 6px;
	}

	.custom-label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.custom-field input {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 15px 16px;
		font-size: 15px;
		color: var(--color-text-primary);
		border: 1.5px solid transparent;
		width: 100%;
		box-sizing: border-box;
	}

	.custom-field input:focus {
		outline: none;
		border-color: var(--color-sage);
	}

	.spacer {
		flex: 1;
	}
</style>
