<script lang="ts">
	import type { Snippet } from 'svelte';

	interface Props {
		label: string;
		primary?: boolean;
		disabled?: boolean;
		onclick?: () => void;
		icon: Snippet;
	}

	let { label, primary = false, disabled = false, onclick, icon }: Props = $props();
</script>

<button class:primary {disabled} {onclick}>
	{@render icon()}
	<span>{label}</span>
</button>

<style>
	button {
		background: var(--color-surface-alt);
		border: none;
		border-radius: 18px;
		padding: 14px 6px;
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 6px;
		cursor: pointer;
	}

	button span {
		font-size: 13px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	button.primary {
		background: var(--color-sage);
	}

	button.primary span {
		color: var(--color-sage-text-on);
	}

	button:disabled {
		opacity: 0.4;
		cursor: default;
	}

	button:disabled span {
		color: var(--color-text-secondary);
	}
</style>
