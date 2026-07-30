<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import LogScreenHeader from '$lib/components/LogScreenHeader.svelte';
	import SavedConfirmation from '$lib/components/SavedConfirmation.svelte';
	import { requireOnboardedBaby } from '$lib/guard';
	import type { HouseholdBaby } from '$lib/households';
	import { logWeight } from '$lib/weights';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	/** UTC calendar date as `YYYY-MM-DD`, matching the backend's `measuredOn` validation (today is
	 *  the latest date accepted). */
	function todayIsoDate(): string {
		return new Date().toISOString().slice(0, 10);
	}

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	/** `bind:value` on `<input type="number">` coerces to a number (or `null` when empty), so this
	 *  must never be typed as a string — calling a string method on it kills the whole effect. */
	let grams: number | null = $state(null);
	let measuredOn = $state(todayIsoDate());
	let savedGrams: number | null = $state(null);
	let errorMessage = $state('');

	$effect(() => {
		requireOnboardedBaby().then((result) => {
			if (!result) return;
			baby = result;
			status = 'ready';
		});
	});

	const canSave = $derived(
		!!baby && grams !== null && Number.isInteger(grams) && grams > 0 && measuredOn.trim() !== ''
	);

	async function handleSave() {
		if (!baby || !canSave || status === 'saving' || grams === null) return;
		const gramsToSave = grams;
		status = 'saving';
		errorMessage = '';
		try {
			await logWeight(baby.id, measuredOn, gramsToSave);
			savedGrams = gramsToSave;
			status = 'ready';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}

	function handleBackToGrowth() {
		goto(resolve('/growth'));
	}

	$effect(() => {
		if (!savedGrams) return;
		const id = setTimeout(handleBackToGrowth, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status !== 'loading' && baby}
	<div class="screen" class:saved-screen={savedGrams}>
		{#if savedGrams}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().growth.add.savedTitle}
				subtitle={t().growth.add.saved(savedGrams)}
				backLabel={t().growth.backToGrowth}
				onBackToToday={handleBackToGrowth}
			/>
		{:else}
			<LogScreenHeader
				babyName={baby.name}
				title={t().growth.add.title}
				onback={handleBackToGrowth}
			/>
			<label class="field">
				<span class="field-label">{t().growth.add.gramsLabel}</span>
				<input
					type="number"
					min="0"
					inputmode="numeric"
					bind:value={grams}
					disabled={status === 'saving'}
				/>
			</label>
			<label class="field">
				<span class="field-label">{t().growth.add.dateLabel}</span>
				<input
					type="date"
					bind:value={measuredOn}
					min={baby.birthDate}
					max={todayIsoDate()}
					disabled={status === 'saving'}
				/>
			</label>
			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			<div class="spacer"></div>
			<Button
				disabled={!canSave || status === 'saving'}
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
		padding: 70px 22px 40px;
		gap: 16px;
	}

	.screen.saved-screen {
		padding: 0;
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 6px;
	}

	.field-label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.field input {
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
		color-scheme: dark;
	}

	/* WebKit sizes date inputs from their intrinsic content and ignores the author width until
	   appearance is reset, which pushed the control past the screen padding on iOS. */
	.field input[type='date'] {
		-webkit-appearance: none;
		appearance: none;
	}

	.field input:focus {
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
