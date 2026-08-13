<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import { DIAPER_VARIATIONS, diaperVariationToRequest } from '#lib/diapers.js';
	import { editEvent } from '#lib/events.js';
	import { formatDiaperType } from '#lib/format.js';
	import { getCurrentHousehold, type HouseholdBaby } from '#lib/households.js';
	import type { DiaperVariation } from '#lib/types.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'saved' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);

	let selected: DiaperVariation = $state(DIAPER_VARIATIONS[0]!);
	let note = $state('');
	let initialNotes = $state('');
	let savedVariation: DiaperVariation | null = $state(null);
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

				const variation = toDiaperVariation(
					page.url.searchParams.get('diaperType'),
					page.url.searchParams.get('size')
				);
				if (!variation) {
					goto(resolve('/'));
					return;
				}

				selected = variation;
				initialNotes = page.url.searchParams.get('notes') ?? '';
				note = initialNotes;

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

	function toDiaperVariation(
		diaperType: string | null,
		size: string | null
	): DiaperVariation | null {
		if (diaperType === 'empty' && !size) return { diaperType, size: null };
		if (
			(diaperType === 'pee' || diaperType === 'poop' || diaperType === 'both') &&
			(size === 'small' || size === 'large')
		) {
			return { diaperType, size };
		}
		return null;
	}

	async function handleSave() {
		if (status === 'saving') return;
		status = 'saving';
		errorMessage = '';
		const eventId = page.params.eventId;
		if (!eventId) {
			goto(resolve('/'));
			return;
		}
		const diaperRequest = diaperVariationToRequest(selected);
		const nextNotes = note.trim();
		const request =
			nextNotes === initialNotes ? diaperRequest : { ...diaperRequest, notes: nextNotes };

		try {
			await editEvent(eventId, request);
			savedVariation = selected;
			status = 'saved';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}

	function handleBack() {
		goto(resolve('/'));
	}

	$effect(() => {
		if (status !== 'saved') return;
		const id = setTimeout(handleBack, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status !== 'loading' && baby}
	<div class={['screen', { 'saved-screen': status === 'saved' }]}>
		{#if status === 'saved' && savedVariation}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().log.diaper.savedTitle}
				subtitle={t().log.diaper.saved(
					formatDiaperType(savedVariation.diaperType, savedVariation.size)
				)}
				onBackToToday={handleBack}
			/>
		{:else}
			<PageHeader
				title={t().log.diaper.editTitle}
				context={t().log.nowContext(baby.name)}
				onback={handleBack}
			/>
			<div class="grid">
				{#each DIAPER_VARIATIONS as variation (`${variation.diaperType}-${variation.size ?? 'empty'}`)}
					<button
						class={[
							'tile',
							{
								selected:
									selected.diaperType === variation.diaperType && selected.size === variation.size
							}
						]}
						aria-label={formatDiaperType(variation.diaperType, variation.size)}
						disabled={status === 'saving'}
						onclick={() => (selected = variation)}
					>
						{#if variation.diaperType === 'both'}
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
			<label class="note-field">
				<span class="note-label">{t().log.diaper.noteLabel}</span>
				<input type="text" bind:value={note} disabled={status === 'saving'} />
			</label>
			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			<div class="spacer"></div>
			<Button onclick={handleSave} disabled={status === 'saving'} pending={status === 'saving'}
				>{t().common.save}</Button
			>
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

	.tile span {
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.tile.selected {
		outline: 1.5px solid var(--color-sage);
	}

	.note-field {
		display: flex;
		flex-direction: column;
		gap: 6px;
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
		max-width: 100%;
		min-width: 0;
		box-sizing: border-box;
	}

	.note-field input:focus {
		outline: none;
		border-color: var(--color-sage);
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}

	.spacer {
		flex: 1;
	}
</style>
