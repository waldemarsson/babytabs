<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import PageHeader from '$lib/components/PageHeader.svelte';
	import SavedConfirmation from '$lib/components/SavedConfirmation.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import { editEvent } from '$lib/events';
	import { formatDiaperType } from '$lib/format';
	import { getCurrentHousehold, type HouseholdBaby } from '$lib/households';
	import type { DiaperType } from '$lib/types';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'saving' | 'saved' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let selected: DiaperType = $state('pee');
	let note = $state('');
	let initialPee = $state(false);
	let initialPoop = $state(false);
	let initialNotes = $state('');
	let savedType: DiaperType | null = $state(null);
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

				const peeParam = page.url.searchParams.get('pee');
				const poopParam = page.url.searchParams.get('poop');
				if (!peeParam || !poopParam) {
					goto(resolve('/'));
					return;
				}

				initialPee = peeParam === 'true';
				initialPoop = poopParam === 'true';
				selected = toDiaperType(initialPee, initialPoop);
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

	function toDiaperType(pee: boolean, poop: boolean): DiaperType {
		if (pee && poop) return 'both';
		if (pee) return 'pee';
		if (poop) return 'poop';
		return 'nothing';
	}

	function toFlags(type: DiaperType): { pee: boolean; poop: boolean } {
		switch (type) {
			case 'pee':
				return { pee: true, poop: false };
			case 'poop':
				return { pee: false, poop: true };
			case 'both':
				return { pee: true, poop: true };
			case 'nothing':
				return { pee: false, poop: false };
		}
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
		const { pee, poop } = toFlags(selected);
		const nextNotes = note.trim();
		const request: { pee?: boolean; poop?: boolean; notes?: string } = {};

		if (pee !== initialPee) request.pee = pee;
		if (poop !== initialPoop) request.poop = poop;
		if (nextNotes !== initialNotes) request.notes = nextNotes;

		try {
			await editEvent(eventId, request);
			savedType = selected;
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
	<div class="screen" class:saved-screen={status === 'saved'}>
		{#if status === 'saved' && savedType}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().log.diaper.savedTitle}
				subtitle={t().log.diaper.saved(formatDiaperType(savedType))}
				onBackToToday={handleBack}
			/>
		{:else}
			<PageHeader
				title={t().log.diaper.editTitle}
				context={t().log.nowContext(baby.name)}
				onback={handleBack}
			/>
			<div class="grid">
				<button class="tile" class:selected={selected === 'pee'} onclick={() => (selected = 'pee')}>
					<svg width="26" height="26" viewBox="0 0 26 26">
						<circle cx="13" cy="13" r="10" fill="var(--color-diaper-pee)" />
					</svg>
					<span>{t().today.diaperType.pee}</span>
				</button>
				<button
					class="tile"
					class:selected={selected === 'poop'}
					onclick={() => (selected = 'poop')}
				>
					<svg width="26" height="26" viewBox="0 0 26 26">
						<circle cx="13" cy="13" r="10" fill="var(--color-diaper-poop)" />
					</svg>
					<span>{t().today.diaperType.poop}</span>
				</button>
				<button
					class="tile"
					class:selected={selected === 'both'}
					onclick={() => (selected = 'both')}
				>
					<svg width="26" height="26" viewBox="0 0 26 26">
						<circle cx="10" cy="13" r="8" fill="var(--color-diaper-pee)" />
						<circle cx="16" cy="13" r="8" fill="var(--color-diaper-poop)" opacity="0.9" />
					</svg>
					<span>{t().today.diaperType.both}</span>
				</button>
				<button
					class="tile"
					class:selected={selected === 'nothing'}
					onclick={() => (selected = 'nothing')}
				>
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
					<span>{t().today.diaperType.nothing}</span>
				</button>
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
