<script lang="ts">
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		title: string;
		onback: () => void;
		context?: string;
	}

	let { title, onback, context = undefined }: Props = $props();
</script>

<header class="page-header">
	<button class="back" onclick={onback} aria-label={t().common.back}>
		<svg width="10" height="16" viewBox="0 0 8 14" aria-hidden="true">
			<path
				d="M7 1L1 7l6 6"
				stroke="currentColor"
				stroke-width="1.8"
				fill="none"
				stroke-linecap="round"
				stroke-linejoin="round"
			/>
		</svg>
	</button>
	<div class="content">
		<h1>{title}</h1>
		{#if context}
			<span class="context">{context}</span>
		{/if}
	</div>
</header>

<style>
	.page-header {
		display: grid;
		grid-template-columns: 44px minmax(0, 1fr);
		align-items: start;
		column-gap: 4px;
		width: 100%;
	}

	.back {
		width: 44px;
		height: 44px;
		display: flex;
		align-items: center;
		justify-content: center;
		padding: 0;
		border: none;
		border-radius: var(--radius-pill);
		background: none;
		color: var(--color-text-tertiary);
		cursor: pointer;
	}

	.back:focus-visible {
		outline: 2px solid var(--color-sage);
		outline-offset: 2px;
	}

	.content {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 4px 12px;
		min-width: 0;
		min-height: 44px;
	}

	h1 {
		flex: 1 1 auto;
		min-width: 0;
		margin: 0;
		color: var(--color-text-primary);
		font-size: 24px;
		font-weight: 800;
		line-height: 1.2;
		overflow-wrap: anywhere;
	}

	.context {
		flex: 0 1 auto;
		min-width: 0;
		color: var(--color-text-secondary);
		font-size: 13px;
		overflow-wrap: anywhere;
	}

	@media (max-width: 360px) {
		.content {
			align-items: start;
		}

		h1 {
			flex-basis: 100%;
		}

		.context {
			flex-basis: 100%;
		}
	}
</style>
