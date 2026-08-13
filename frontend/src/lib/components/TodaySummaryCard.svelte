<script lang="ts">
	import SleepIcon from './icons/SleepIcon.svelte';
	import BottleIcon from './icons/BottleIcon.svelte';
	import DiaperIcon from './icons/DiaperIcon.svelte';
	import { t } from '#lib/i18n/state.svelte.js';
	import type { SummaryRow } from '#lib/today-view-model.js';

	interface Props {
		/** Today's totals, already formatted *and filtered* by the route: one row per event type
		 *  with something logged today, in the status tile row's order. An empty list means the day
		 *  is empty and the route doesn't render the card at all. */
		rows: SummaryRow[];
	}

	let { rows }: Props = $props();

	const labels = $derived({
		sleep: t().today.dailySummary.sleep,
		feed: t().today.dailySummary.feed,
		diapers: t().today.dailySummary.diapers
	});
</script>

<div class="summary-card">
	{#each rows as row (row.kind)}
		<div class="summary-row">
			<!-- The tiles directly above use the same three glyphs, so the icon carries the category
			     before the label is read. Feed always takes the bottle glyph: unlike the tile, this
			     row tallies the whole day across both methods and has no single feed to name. -->
			<span class="summary-icon">
				{#if row.kind === 'sleep'}
					<SleepIcon size={14} />
				{:else if row.kind === 'feed'}
					<BottleIcon size={14} />
				{:else}
					<DiaperIcon size={14} />
				{/if}
			</span>
			<span class="summary-label">{labels[row.kind]}</span>
			<span class="summary-breakdown">{row.breakdown}</span>
			<span class="summary-total">{row.total}</span>
		</div>
	{/each}
</div>

<style>
	/* 20px, matching the vitamin D strip and the tiles it sits under rather than `--radius-card` —
	   this is one of the screen's small cards, not a hero. */
	.summary-card {
		background: var(--color-surface-alt);
		border-radius: 20px;
		padding: 12px 14px;
		display: flex;
		flex-direction: column;
		gap: 8px;
	}

	/* A row is only as tall as its own content, which is the whole point of the shape: the column
	   layout this replaced had to reserve a second value line in all three columns so their
	   sub-lines shared a baseline, and only a mixed feed day ever filled it. */
	.summary-row {
		display: flex;
		align-items: center;
		gap: 8px;
		min-width: 0;
	}

	.summary-icon {
		display: flex;
		flex-shrink: 0;
	}

	.summary-label {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		flex-shrink: 0;
	}

	/* The one flexible column, so a long diaper breakdown ellipses rather than pushing the total
	   off the card's right edge. */
	.summary-breakdown {
		flex: 1;
		min-width: 0;
		font-size: 11.5px;
		color: var(--color-text-tertiary);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	/* Tabular figures so the totals read as a column against the shared right edge even though the
	   labels beside them are different widths. */
	.summary-total {
		flex-shrink: 0;
		font-size: 14.5px;
		font-weight: 700;
		color: var(--color-text-primary);
		font-variant-numeric: tabular-nums;
		white-space: nowrap;
	}
</style>
