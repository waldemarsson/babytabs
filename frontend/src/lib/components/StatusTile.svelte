<script lang="ts">
	import type { Snippet } from 'svelte';
	import Spinner from './Spinner.svelte';
	import WarningIcon from './icons/WarningIcon.svelte';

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
		/** A non-empty value turns on the warning skin *and* supplies the visually-hidden cue
		 *  sentence that joins the tile's accessible name — one prop rather than a `warning: boolean`
		 *  + `warningLabel: string` pair, so "warned but silent to a screen reader" is unrepresentable.
		 *  The generic tile carries no vitamin-D copy; the caller decides what the sentence says. */
		warning?: string;
	}

	let {
		label,
		value,
		meta,
		icon,
		onclick,
		primary = false,
		disabled = false,
		pending = false,
		warning = ''
	}: Props = $props();
</script>

<!-- The label row lives in its own snippet, not inline in `body`, so the whitespace-collapse
     workaround it needs stays contained to this one small block instead of spreading across the
     wider markup, where a later reformat of a neighbouring line could break it without anyone
     noticing. No whitespace between the tags below: Svelte's default whitespace collapsing turns
     any source gap here into a stray leading space in the label's text content, which breaks
     every exact-text tile lookup elsewhere (`TodayStatusPanel.test.ts`'s `tile()`). Spacing
     between the icon and the text comes from the flex `gap` in the stylesheet instead. -->
{#snippet labelRow()}
	<span class="status-tile-label"
		>{#if warning}<span class="status-tile-warning-icon"><WarningIcon size={11} /></span>{/if}<span
			class="status-tile-label-text">{label}</span
		></span
	>
{/snippet}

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
		{@render labelRow()}
		<span class="status-tile-value">{value}</span>
		{#if meta}
			<span class="status-tile-meta">{meta}</span>
		{/if}
		{#if warning}
			<span class="sr-only">{warning}</span>
		{/if}
	</div>
{/snippet}

{#if onclick}
	<button
		type="button"
		class="status-tile"
		class:primary
		class:pending
		class:warning
		disabled={disabled || pending}
		aria-busy={pending}
		{onclick}
	>
		{@render body()}
	</button>
{:else}
	<div class="status-tile inert" class:primary class:warning>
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

	/* A flex row so the warning glyph sits beside the label text rather than above it — the label
	   row is where the non-colour cue lives (see `WarningIcon` in the markup above). */
	.status-tile-label {
		display: flex;
		align-items: center;
		gap: 3px;
		min-width: 0;
	}

	.status-tile-warning-icon {
		display: flex;
		flex-shrink: 0;
	}

	/* Same truncation treatment as the value and meta rows: today's four labels are short fixed
	   English words, but a longer translation should clip inside the tile like everything else
	   rather than spilling past its rounded edge. */
	.status-tile-label-text {
		font-size: 10px;
		line-height: 1.3;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
		min-width: 0;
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

	/* The amber warning skin — a tint and a border, not a red alert (spec.md: "early nudge over
	   urgent alarm"). `box-sizing: border-box` is global, so the 1px border does not change the
	   tile's outer box and the grid row stays aligned; only the padding's content box shrinks by
	   1px, which is why this needs no padding compensation. */
	.status-tile.warning {
		background: var(--color-warning-bg);
		border: 1px solid var(--color-warning-border);
	}

	.status-tile.warning .status-tile-label-text,
	.status-tile.warning .status-tile-value {
		color: var(--color-warning);
	}

	.status-tile:disabled {
		opacity: 0.5;
		cursor: default;
	}

	/* A spinning icon at 50% opacity looks broken, not busy. */
	.status-tile.pending:disabled {
		opacity: 0.85;
	}

	/* Same escape as `.pending:disabled` above: the warning is still true while offline, and the
	   border/tint still separate the tile from a tappable one at 0.85 — the message outranks the
	   slightly weakened "can't tap this" signal (spec.md's offline edge case). */
	.status-tile.warning:disabled {
		opacity: 0.85;
	}
</style>
