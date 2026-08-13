<script lang="ts">
	import Spinner from '#lib/components/Spinner.svelte';
	import type { BreastSide } from '#lib/breastfeed.js';
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		suggestedSide: BreastSide;
		/** The side whose start is currently in flight, so only that button shows a spinner. */
		startingSide?: BreastSide | null;
		disabled?: boolean;
		onstart: (side: BreastSide) => void;
	}

	let { suggestedSide, startingSide = null, disabled = false, onstart }: Props = $props();

	function sideLabel(side: BreastSide): string {
		return side === 'left' ? t().today.breast.left : t().today.breast.right;
	}

	function startLabel(side: BreastSide): string {
		return side === 'left' ? t().log.breastfeed.startLeft : t().log.breastfeed.startRight;
	}

	// Suggested side first and styled primary; the other side stays one tap away rather than behind
	// a screen, so the recommendation guides without gating.
	const orderedSides = $derived<BreastSide[]>(
		suggestedSide === 'left' ? ['left', 'right'] : ['right', 'left']
	);
</script>

<div class="suggestion-banner">
	{t().log.breastfeed.suggestedStartBefore}<span class="emphasis">{sideLabel(suggestedSide)}</span>
</div>
<div class="start-buttons">
	{#each orderedSides as side, index (side)}
		<button
			class={['start-btn', { primary: index === 0 }]}
			{disabled}
			onclick={() => onstart(side)}
		>
			<span class={{ 'sr-only': startingSide === side }}>{startLabel(side)}</span>
			{#if startingSide === side}
				<Spinner color={index === 0 ? 'var(--color-sage-text-on)' : 'var(--color-text-primary)'} />
			{/if}
		</button>
	{/each}
</div>

<style>
	.suggestion-banner {
		background: var(--color-sage-tint-bg);
		border: 1px solid var(--color-sage-tint-border);
		border-radius: 18px;
		padding: 14px 16px;
		font-size: 14px;
		color: #d7d5d0;
	}

	.suggestion-banner .emphasis {
		font-weight: 800;
		color: var(--color-text-primary);
	}

	.start-buttons {
		display: flex;
		flex-direction: column;
		gap: 12px;
		margin-top: 4px;
	}

	.start-btn {
		background: var(--color-surface);
		border: none;
		border-radius: 20px;
		padding: 20px;
		display: flex;
		align-items: center;
		justify-content: center;
		text-align: center;
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
		cursor: pointer;
	}

	.start-btn.primary {
		background: var(--color-sage);
		color: var(--color-sage-text-on);
		font-weight: 800;
	}

	.start-btn:disabled {
		opacity: 0.5;
		cursor: default;
	}
</style>
