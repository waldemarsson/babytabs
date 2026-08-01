<script lang="ts">
	import { t } from '$lib/i18n/state.svelte';
	import type { SummaryColumn } from '$lib/today-view-model';

	interface Props {
		/** Today's totals, already formatted by the route — `values` is the headline number (two
		 *  lines for feed, whose units don't add up) and `meta` the count beneath it, omitted when
		 *  the column has nothing to add. */
		sleep: SummaryColumn;
		feed: SummaryColumn;
		diapers: SummaryColumn;
	}

	let { sleep, feed, diapers }: Props = $props();

	// Built as a list rather than three copies of the same three-element block. The order is the
	// status tile row's, deliberately — the card is read as its totals, tile by tile.
	const columns = $derived([
		{ label: t().today.dailySummary.sleep, column: sleep },
		{ label: t().today.dailySummary.feed, column: feed },
		{ label: t().today.dailySummary.diapers, column: diapers }
	]);
</script>

<div class="summary-card">
	<div class="summary-heading">{t().today.dailySummary.heading}</div>
	<div class="summary-columns">
		{#each columns as { label, column } (label)}
			<div class="summary-column">
				<span class="summary-label">{label}</span>
				<!-- Fixed two-line block whatever the column holds, so the three metas below it share
				     one baseline instead of stepping down under the two-line feed value. -->
				<div class="summary-values">
					{#each column.values as line (line)}
						<span class="summary-value">{line}</span>
					{/each}
				</div>
				{#if column.meta}
					<span class="summary-meta">{column.meta}</span>
				{/if}
			</div>
		{/each}
	</div>
</div>

<style>
	/* 20px, matching the vitamin D strip and the tiles it sits under rather than `--radius-card` —
	   this is one of the screen's small cards, not a hero. */
	.summary-card {
		background: var(--color-surface-alt);
		border-radius: 20px;
		padding: 15px;
		display: flex;
		flex-direction: column;
		gap: 10px;
	}

	.summary-heading {
		font-size: 10.5px;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	/* Equal thirds, so the three columns line up with the tile row above even when one value is
	   much longer than its neighbours. */
	.summary-columns {
		display: grid;
		grid-template-columns: repeat(3, 1fr);
		gap: 10px;
	}

	.summary-column {
		display: flex;
		flex-direction: column;
		gap: 2px;
		min-width: 0;
	}

	.summary-label {
		font-size: 10.5px;
		font-weight: 600;
		color: var(--color-text-tertiary);
	}

	/* Two lines' worth of room in every column, occupied or not — the feed column needs both (its
	   two units don't add up) and the others need the alignment. 2.4em against the block's own
	   15px is exactly two 1.2 line-heights. */
	.summary-values {
		display: flex;
		flex-direction: column;
		font-size: 15px;
		min-height: 2.4em;
	}

	.summary-value {
		font-size: 15px;
		line-height: 1.2;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.summary-meta {
		font-size: 12px;
		color: var(--color-text-secondary);
	}
</style>
