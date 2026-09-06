<script lang="ts">
	import Button from './Button.svelte';
	import { t } from '#lib/i18n/state.svelte.js';
	import type { LeapState } from '#lib/leap-schedule.js';

	interface Props {
		/** The one leap Today shows, already chosen by `cardLeap` — this component picks nothing. */
		leap: LeapState;
		/** Fired when the caregiver marks it started or done. The route owns the request. */
		onmark: (mark: 'inProgress' | 'completed') => void;
		pending: boolean;
		errorMessage?: string;
		onopen: () => void;
	}

	let { leap, onmark, pending, errorMessage = '', onopen }: Props = $props();

	const catalogue = $derived(
		t().leaps.catalogue[`leap${leap.number}` as keyof ReturnType<typeof t>['leaps']['catalogue']]
	);

	// One line under the name: when it starts, or how long it has been running. `daysUntilStart`
	// goes negative once the window has opened, which is what distinguishes the two cases.
	const timing = $derived.by(() => {
		const card = t().leaps.card;
		if (leap.daysUntilStart > 0) return card.startsInDays(leap.daysUntilStart);
		if (leap.daysUntilStart === 0) return card.startsToday;
		return card.startedDaysAgo(-leap.daysUntilStart);
	});

	// An upcoming leap can only be started; an ongoing one can only be finished. Offering both at
	// once would ask the caregiver to answer a question the card has already answered.
	const isRunning = $derived(leap.status === 'ongoing' || leap.status === 'inProgress');
</script>

<section class="leap-card">
	<button type="button" class="leap-open" onclick={onopen}>
		<div class="leap-heading">
			<span class="leap-number">{t().leaps.numbered(leap.number)}</span>
			<span class="leap-timing">{timing}</span>
		</div>
		<h2 class="leap-name">{catalogue.name}</h2>
		<p class="leap-description">{catalogue.description}</p>
	</button>

	{#if errorMessage}
		<p role="alert" class="leap-error">{errorMessage}</p>
	{/if}

	<Button
		variant="text"
		type="button"
		disabled={pending}
		{pending}
		onclick={() => onmark(isRunning ? 'completed' : 'inProgress')}
	>
		{isRunning ? t().leaps.actions.markCompleted : t().leaps.actions.markInProgress}
	</Button>
</section>

<style>
	.leap-card {
		background: var(--color-surface-alt);
		border-radius: 20px;
		padding: 14px;
		display: flex;
		flex-direction: column;
		gap: 10px;
	}

	/* The whole block is the link through to the overview; the action button below sits outside it
	   so a tap on "mark as done" never also navigates. */
	.leap-open {
		display: block;
		width: 100%;
		background: none;
		border: none;
		padding: 0;
		text-align: left;
		font-family: inherit;
		cursor: pointer;
	}

	.leap-heading {
		display: flex;
		align-items: baseline;
		justify-content: space-between;
		gap: 10px;
	}

	.leap-number {
		font-size: 11px;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--color-sage);
	}

	.leap-timing {
		font-size: 11px;
		color: var(--color-text-secondary);
	}

	.leap-name {
		font-size: 16px;
		font-weight: 700;
		color: var(--color-text-primary);
		margin: 4px 0 0;
	}

	.leap-description {
		font-size: 13px;
		line-height: 1.4;
		color: var(--color-text-secondary);
		margin: 4px 0 0;
	}

	.leap-error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
