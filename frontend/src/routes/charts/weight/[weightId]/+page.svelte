<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import { deleteEvent, editEvent } from '#lib/events.js';
	import type { HouseholdBaby } from '#lib/households.js';
	import { appDateString } from '#lib/app-timezone.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'saved' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	/** `bind:value` on `<input type="number">` coerces to a number (or `null` when empty), so this
	 *  must never be typed as a string — calling a string method on it kills the whole effect. */
	let grams: number | null = $state(null);
	let measuredOn = $state('');
	let initialGrams = $state(0);
	let initialMeasuredOn = $state('');
	let savedGrams: number | null = $state(null);
	let errorMessage = $state('');
	let confirmingDelete = $state(false);
	let deletePending = $state(false);
	let deleteErrorMessage = $state('');

	$effect(() => {
		requireOnboardedBaby().then((result) => {
			if (!result) return;

			const gramsParam = page.url.searchParams.get('grams');
			const measuredOnParam = page.url.searchParams.get('measuredOn');
			const parsedGrams = gramsParam ? Number(gramsParam) : NaN;
			if (!measuredOnParam || !Number.isFinite(parsedGrams) || parsedGrams <= 0) {
				goto(resolve('/charts/weight'));
				return;
			}

			initialGrams = parsedGrams;
			initialMeasuredOn = measuredOnParam;
			grams = parsedGrams;
			measuredOn = measuredOnParam;
			baby = result;
			status = 'ready';
		});
	});

	/** Nothing edited means an empty PATCH body, so Save stays disabled until something differs. */
	const dirty = $derived(grams !== initialGrams || measuredOn !== initialMeasuredOn);
	const canSave = $derived(
		grams !== null && Number.isInteger(grams) && grams > 0 && measuredOn.trim() !== '' && dirty
	);

	async function handleSave() {
		if (!canSave || status === 'saving' || grams === null) return;
		const gramsToSave = grams;
		status = 'saving';
		errorMessage = '';
		const weightId = page.params.weightId;
		if (!weightId) {
			goto(resolve('/charts/weight'));
			return;
		}

		const request: { measuredOn?: string; grams?: number } = {};
		if (gramsToSave !== initialGrams) request.grams = gramsToSave;
		if (measuredOn !== initialMeasuredOn) request.measuredOn = measuredOn;

		try {
			await editEvent(weightId, request);
			savedGrams = gramsToSave;
			status = 'saved';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}

	async function confirmDelete(): Promise<void> {
		const weightId = page.params.weightId;
		if (!weightId || deletePending) return;
		deletePending = true;
		deleteErrorMessage = '';
		try {
			await deleteEvent(weightId);
			goto(resolve('/charts/weight'));
		} catch (err) {
			deleteErrorMessage = err instanceof Error ? err.message : String(err);
			deletePending = false;
			confirmingDelete = false;
		}
	}

	function handleBackToCharts() {
		goto(resolve('/charts/weight'));
	}

	$effect(() => {
		if (status !== 'saved') return;
		const id = setTimeout(handleBackToCharts, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status !== 'loading' && baby}
	<div class={['screen', { 'saved-screen': status === 'saved' }]}>
		{#if status === 'saved' && savedGrams}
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
				title={t().charts.edit.title}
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

			{#if confirmingDelete}
				<div class="inline-confirm-wrap">
					<p class="confirm-prompt">{t().charts.edit.deleteConfirmPrompt}</p>
					<div class="inline-confirm">
						<button
							type="button"
							class="cancel"
							onclick={() => (confirmingDelete = false)}
							disabled={deletePending}
						>
							{t().common.cancel}
						</button>
						<Button variant="danger" pending={deletePending} onclick={confirmDelete}>
							{t().charts.edit.deleteWeight}
						</Button>
					</div>
				</div>
			{:else}
				<Button variant="danger" onclick={() => (confirmingDelete = true)}>
					{t().charts.edit.deleteWeight}
				</Button>
			{/if}
			{#if deleteErrorMessage}
				<p role="alert" class="error">{deleteErrorMessage}</p>
			{/if}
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

	.inline-confirm-wrap {
		display: flex;
		flex-direction: column;
		gap: 8px;
	}

	.confirm-prompt {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.inline-confirm {
		display: flex;
		align-items: center;
		gap: 10px;
	}

	.cancel {
		background: none;
		border: 1px solid rgba(255, 255, 255, 0.2);
		color: var(--color-text-primary);
		border-radius: var(--radius-pill);
		padding: 14px 18px;
		font-size: 13px;
		font-weight: 600;
		cursor: pointer;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
