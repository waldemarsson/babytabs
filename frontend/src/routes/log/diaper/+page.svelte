<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import Spinner from '#lib/components/Spinner.svelte';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import { getCurrentHousehold, type HouseholdBaby } from '#lib/households.js';
	import { DIAPER_VARIATIONS, logDiaper } from '#lib/diapers.js';
	import type { DiaperVariation } from '#lib/types.js';
	import { formatDiaperType } from '#lib/format.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);

	let savedVariation: DiaperVariation | null = $state(null);
	let savingVariation: DiaperVariation | null = $state(null);
	let noteOpen = $state(false);
	let note = $state('');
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

	async function handleLog(variation: DiaperVariation) {
		if (!baby || status === 'saving') return;
		status = 'saving';
		savingVariation = variation;
		errorMessage = '';
		const trimmedNote = noteOpen ? note.trim() : '';

		try {
			await logDiaper(baby.id, variation, trimmedNote || undefined);
			savedVariation = variation;
			status = 'ready';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		} finally {
			savingVariation = null;
		}
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}

	$effect(() => {
		if (!savedVariation) return;
		const id = setTimeout(handleBackToToday, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status !== 'loading' && baby}
	<div class={['screen', { 'saved-screen': savedVariation }]}>
		{#if savedVariation}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().log.diaper.savedTitle}
				subtitle={t().log.diaper.saved(
					formatDiaperType(savedVariation.diaperType, savedVariation.size)
				)}
				onBackToToday={handleBackToToday}
			/>
		{:else}
			<PageHeader
				title={t().log.diaper.title}
				context={t().log.nowContext(baby.name)}
				onback={handleBackToToday}
			/>
			<div class="grid">
				{#each DIAPER_VARIATIONS as variation (`${variation.diaperType}-${variation.size ?? 'empty'}`)}
					<button
						class="tile"
						aria-label={formatDiaperType(variation.diaperType, variation.size)}
						disabled={status === 'saving'}
						onclick={() => handleLog(variation)}
					>
						{#if savingVariation === variation}
							<Spinner size={26} color="var(--color-sage)" />
						{:else if variation.diaperType === 'both'}
							<svg width="26" height="26" viewBox="0 0 26 26">
								<circle cx="10" cy="13" r="8" fill="var(--color-diaper-pee)" />
								<circle cx="16" cy="13" r="8" fill="var(--color-diaper-poop)" opacity="0.9" />
							</svg>
						{:else if variation.diaperType === 'empty'}
							<svg width="26" height="26" viewBox="0 0 26 26">
								<circle
									cx="13"
									cy="13"
									r="10"
									fill="none"
									stroke="var(--color-text-disabled)"
									stroke-width="2"
								/>
							</svg>
						{:else}
							<svg width="26" height="26" viewBox="0 0 26 26">
								<circle
									cx="13"
									cy="13"
									r="10"
									fill={variation.diaperType === 'pee'
										? 'var(--color-diaper-pee)'
										: 'var(--color-diaper-poop)'}
								/>
							</svg>
						{/if}
						<span>{formatDiaperType(variation.diaperType, variation.size)}</span>
					</button>
				{/each}
			</div>
			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			{#if noteOpen}
				<label class="note-field">
					<span class="note-label">{t().log.diaper.noteLabel}</span>
					<input type="text" bind:value={note} disabled={status === 'saving'} />
				</label>
			{:else}
				<button class="add-note" onclick={() => (noteOpen = true)}>
					{t().log.diaper.addNote}
				</button>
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

	.grid {
		display: grid;
		grid-template-columns: 1fr 1fr;
		gap: 12px;
	}

	.tile {
		background: var(--color-surface);
		border: none;
		border-radius: 22px;
		padding: 22px 10px;
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 10px;
		cursor: pointer;
	}

	.tile:disabled {
		opacity: 0.6;
		cursor: not-allowed;
	}

	.tile span {
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}

	.add-note {
		background: none;
		border: none;
		padding: 0;
		cursor: pointer;
		text-align: center;
		font-size: 13.5px;
		font-weight: 600;
		color: var(--color-sage);
		margin-top: 4px;
	}

	.note-field {
		display: flex;
		flex-direction: column;
		gap: 6px;
		margin-top: 4px;
	}

	.note-label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.note-field input {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 15px 16px;
		font-size: 15px;
		color: var(--color-text-primary);
		border: 1.5px solid transparent;
		width: 100%;
		box-sizing: border-box;
	}

	.note-field input:focus {
		outline: none;
		border-color: var(--color-sage);
	}
</style>
