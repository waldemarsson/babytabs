<script lang="ts">
	import { t } from '$lib/i18n/state.svelte';

	interface Props {
		onclick: () => void;
	}

	let { onclick }: Props = $props();
</script>

<button class="back" {onclick} aria-label={t().common.back}>
	<svg width="10" height="16" viewBox="0 0 8 14">
		<path
			d="M7 1L1 7l6 6"
			stroke="var(--color-text-tertiary)"
			stroke-width="1.8"
			fill="none"
			stroke-linecap="round"
			stroke-linejoin="round"
		/>
	</svg>
</button>

<style>
	.back {
		background: none;
		border: none;
		padding: 4px;
		margin: 0 0 4px -4px;
		cursor: pointer;
		display: flex;
	}
</style>
