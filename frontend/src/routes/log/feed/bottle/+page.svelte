<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import { logBottle } from '#lib/bottles.js';
	import { getCurrentHousehold, type HouseholdBaby } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	const PRESET_AMOUNTS = [30, 60, 90, 120];

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let selectedAmount: number | null = $state(null);
	let customOpen = $state(false);
	/** `bind:value` on `<input type="number">` coerces to a number (or `null` when empty), so this
	 *  must never be typed as a string — calling a string method on it kills the whole effect. */
	let customAmount: number | null = $state(null);
	let savedAmount: number | null = $state(null);
	let errorMessage = $state('');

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
					})
					.catch(() => goto(resolve('/login')));
			})
			.catch(() => goto(resolve('/login')));
	});

	const amountToSave = $derived(
		customOpen && customAmount !== null && Number.isInteger(customAmount) && customAmount > 0
			? customAmount
			: selectedAmount
	);

	function selectPreset(amount: number) {
		selectedAmount = amount;
		customOpen = false;
		customAmount = null;
	}

	function openCustom() {
		customOpen = true;
		selectedAmount = null;
	}

	async function handleSave() {
		if (!baby || !amountToSave || status === 'saving') return;
		status = 'saving';
		errorMessage = '';
		try {
			await logBottle(baby.id, amountToSave);
			savedAmount = amountToSave;
			status = 'ready';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}

	function handleBack() {
		goto(resolve('/log/feed'));
	}

	$effect(() => {
		if (!savedAmount) return;
		const id = setTimeout(handleBackToToday, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status !== 'loading' && baby}
	<div class="screen" class:saved-screen={savedAmount}>
		{#if savedAmount}
			<SavedConfirmation
				accentColor="var(--color-peach)"
				tintBackground="rgba(227,160,114,0.18)"
				title={t().log.bottle.savedTitle}
				subtitle={t().log.bottle.saved(savedAmount)}
				onBackToToday={handleBackToToday}
			/>
		{:else}
			<PageHeader
				title={t().log.bottle.title}
				context={t().log.nowContext(baby.name)}
				onback={handleBack}
			/>
			<div class="grid">
				{#each PRESET_AMOUNTS as amount (amount)}
					<button
						class="tile"
						class:selected={selectedAmount === amount}
						disabled={status === 'saving'}
						onclick={() => selectPreset(amount)}
					>
						{amount} ml
					</button>
				{/each}
			</div>
			{#if customOpen}
				<label class="custom-field">
					<span class="custom-label">{t().log.bottle.customAmountLabel}</span>
					<input
						type="number"
						min="0"
						inputmode="numeric"
						bind:value={customAmount}
						disabled={status === 'saving'}
					/>
				</label>
			{:else}
				<button class="custom-amount" disabled={status === 'saving'} onclick={openCustom}>
					{t().log.bottle.customAmount}
				</button>
			{/if}
			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			<div class="spacer"></div>
			<Button
				disabled={!amountToSave || status === 'saving'}
				pending={status === 'saving'}
				onclick={handleSave}
			>
				{t().common.save}
			</Button>
		{/if}
	</div>
{/if}

<style>
	.screen {
		padding: 24px 22px 40px;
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

	.custom-amount:disabled {
		opacity: 0.6;
		cursor: not-allowed;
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
		max-width: 100%;
		min-width: 0;
		box-sizing: border-box;
	}

	.custom-field input:focus {
		outline: none;
		border-color: var(--color-sage);
	}

	.spacer {
		flex: 1;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
