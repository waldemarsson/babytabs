<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import type { HouseholdBaby } from '#lib/households.js';
	import { logWeight } from '#lib/weights.js';
	import { appDateString } from '#lib/app-timezone.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	/** `bind:value` on `<input type="number">` coerces to a number (or `null` when empty), so this
	 *  must never be typed as a string — calling a string method on it kills the whole effect. */
	let grams: number | null = $state(null);
	let measuredOn = $state(appDateString(new Date()));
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

	function handleBackToCharts() {
		goto(resolve('/charts/weight'));
	}

	$effect(() => {
		if (!savedGrams) return;
		const id = setTimeout(handleBackToCharts, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status !== 'loading' && baby}
	<div class={['screen', { 'saved-screen': savedGrams }]}>
		{#if savedGrams}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().charts.add.savedTitle}
				subtitle={t().charts.add.saved(savedGrams)}
				backLabel={t().charts.backToCharts}
				onBackToToday={handleBackToCharts}
			/>
		{:else}
			<PageHeader
				title={t().charts.add.title}
				context={t().log.nowContext(baby.name)}
				onback={handleBackToCharts}
			/>
			<label class="field">
				<span class="field-label">{t().charts.add.gramsLabel}</span>
				<input
					type="number"
					min="0"
					inputmode="numeric"
					bind:value={grams}
					disabled={status === 'saving'}
				/>
			</label>
			<label class="field">
				<span class="field-label">{t().charts.add.dateLabel}</span>
				<input
					type="date"
					bind:value={measuredOn}
					min={baby.birthDate}
					max={appDateString(new Date())}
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
		padding: 24px 22px 40px;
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
