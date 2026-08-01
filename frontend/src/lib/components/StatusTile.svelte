<script lang="ts">
	import type { Snippet } from 'svelte';
	import Spinner from './Spinner.svelte';

	interface Props {
		label: string;
		value: string;
		meta?: string;
		icon: Snippet;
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

<button
	type="button"
	class="status-tile"
	class:primary
	class:pending
	disabled={disabled || pending}
	aria-busy={pending}
	{onclick}
>
	<div class="status-tile-icon">
		{#if pending}
			<Spinner color={primary ? 'var(--color-sage-text-on)' : 'var(--color-text-primary)'} />
		{:else}
			{@render icon()}
		{/if}
	</div>
	<span class="status-tile-label">{label}</span>
	<span class="status-tile-value">{value}</span>
	{#if meta}
		<span class="status-tile-meta">{meta}</span>
	{/if}
</button>

<style>
	.status-tile {
		flex: 1;
		min-width: 0;
		background: var(--color-surface-alt);
		border: none;
		border-radius: 20px;
		padding: 14px 12px;
		display: flex;
		flex-direction: column;
		align-items: flex-start;
		gap: 3px;
		text-align: left;
		cursor: pointer;
	}

	.status-tile-icon {
		width: 26px;
		height: 26px;
		border-radius: 999px;
		background: rgba(255, 255, 255, 0.08);
		display: flex;
		align-items: center;
		justify-content: center;
		margin-bottom: 5px;
	}

	.status-tile-label {
		font-size: 10.5px;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	.status-tile-value {
		width: 100%;
		font-size: 14.5px;
		font-weight: 700;
		color: var(--color-text-primary);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	.status-tile-meta {
		font-size: 12px;
		color: var(--color-text-secondary);
	}

	/* Live state — currently sleeping — echoes the old active-feed stat card and the primary
	   quick-action button: a filled sage tile reads as "happening now" against its two neutral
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

	.status-tile.pending:disabled {
		opacity: 0.85;
	}
</style>
