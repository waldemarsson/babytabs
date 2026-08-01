<script lang="ts">
	import type { Snippet } from 'svelte';
	import Spinner from './Spinner.svelte';

	interface Props {
		label: string;
		value: string;
		meta?: string;
		icon: Snippet;
		/** Omitted for a tile with nothing to do — which renders as a plain `<div>` rather than a
		 *  disabled button, so inert really means inert (vitamin D once taken has no toggle-off). */
		onclick?: () => void;
		primary?: boolean;
		disabled?: boolean;
		pending?: boolean;
	}

	let {
		label,
		value,
		meta,
		icon,
		onclick,
		primary = false,
		disabled = false,
		pending = false
	}: Props = $props();
</script>

<!-- One body, two wrappers. The button/div split is about whether the tile can be tapped at all;
     everything inside it is identical, so it lives in a snippet instead of being written twice. -->
{#snippet body()}
	<div class="status-tile-icon">
		{#if pending}
			<Spinner color={primary ? 'var(--color-sage-text-on)' : 'var(--color-text-primary)'} />
		{:else}
			{@render icon()}
		{/if}
	</div>
	<!-- Three rows, each with the cell's full width to itself. Sharing a row cost more than it
	     saved: at 320px of screen content a tile's text column is ~100px, so a label and a meta
	     side by side left neither enough room and forced the copy shorter than it wanted to be. -->
	<div class="status-tile-text">
		<span class="status-tile-label">{label}</span>
		<span class="status-tile-value">{value}</span>
		{#if meta}
			<span class="status-tile-meta">{meta}</span>
		{/if}
	</div>
{/snippet}

{#if onclick}
	<button
		type="button"
		class="status-tile"
		class:primary
		class:pending
		disabled={disabled || pending}
		aria-busy={pending}
		{onclick}
	>
		{@render body()}
	</button>
{:else}
	<div class="status-tile inert" class:primary>
		{@render body()}
	</div>
{/if}

<style>
	/* Icon beside the text, not above it — that alone is 31px per tile, which is what makes the
	   2×2 grid shorter than the row of three it replaced. */
	.status-tile {
		width: 100%;
		min-width: 0;
		background: var(--color-surface-alt);
		border: none;
		border-radius: 20px;
		/* Tighter vertically than horizontally: three text rows is the height cost, so the padding
		   gives some of it back without letting the tile fall under the 44px touch minimum. */
		padding: 10px;
		display: flex;
		align-items: center;
		gap: 8px;
		text-align: left;
		cursor: pointer;
	}

	.status-tile.inert {
		cursor: default;
	}

	.status-tile-icon {
		width: 26px;
		height: 26px;
		border-radius: 999px;
		background: rgba(255, 255, 255, 0.08);
		display: flex;
		align-items: center;
		justify-content: center;
		flex-shrink: 0;
	}

	/* `flex: 1` matters as much as `min-width: 0`: without it the block sizes to its content and a
	   long status pushes past the tile instead of ellipsing inside it. */
	/* Three tight rows. `gap: 1px` rather than the usual 2–4: with the icon beside them the block
	   is the tile's whole height, so every pixel between rows is a pixel of screen. */
	.status-tile-text {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 1px;
		min-width: 0;
	}

	/* Same truncation treatment as the value and meta rows: today's four labels are short fixed
	   English words, but a longer translation should clip inside the tile like everything else
	   rather than spilling past its rounded edge. */
	.status-tile-label {
		font-size: 10px;
		line-height: 1.3;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	.status-tile-meta {
		font-size: 11px;
		line-height: 1.3;
		color: var(--color-text-secondary);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	.status-tile-value {
		width: 100%;
		font-size: 14.5px;
		line-height: 1.25;
		font-weight: 700;
		color: var(--color-text-primary);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	/* Live state — currently sleeping — echoes the old active-feed stat card and the primary
	   quick-action button: a filled sage tile reads as "happening now" against its neutral
	   siblings. */
	.status-tile.primary {
		background: var(--color-sage);
	}

	.status-tile.primary .status-tile-icon {
		background: rgba(18, 32, 26, 0.15);
	}

	.status-tile.primary .status-tile-label,
	.status-tile.primary .status-tile-value {
		color: var(--color-sage-text-on);
	}

	.status-tile.primary .status-tile-meta {
		color: var(--color-sage-text-on);
		opacity: 0.75;
	}

	.status-tile:disabled {
		opacity: 0.5;
		cursor: default;
	}

	/* A spinning icon at 50% opacity looks broken, not busy. */
	.status-tile.pending:disabled {
		opacity: 0.85;
	}
</style>
