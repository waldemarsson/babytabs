<script lang="ts">
	import type { Snippet } from 'svelte';

	interface Props {
		variant?: 'primary' | 'text' | 'text-muted';
		type?: 'button' | 'submit';
		disabled?: boolean;
		onclick?: () => void;
		children: Snippet;
	}

	let {
		variant = 'primary',
		type = 'button',
		disabled = false,
		onclick,
		children
	}: Props = $props();
</script>

<button {type} class={variant} {disabled} {onclick}>
	{@render children()}
</button>

<style>
	button {
		border: none;
		background: none;
		cursor: pointer;
		padding: 0;
	}

	button:disabled {
		cursor: default;
	}

	.primary {
		width: 100%;
		background: var(--color-sage);
		color: var(--color-sage-text-on);
		border-radius: var(--radius-pill);
		padding: 16px 0;
		font-size: 15.5px;
		font-weight: 700;
	}

	.primary:disabled {
		opacity: 0.5;
	}

	.text {
		font-size: 13.5px;
		color: var(--color-sage);
		font-weight: 600;
		text-align: center;
	}

	.text-muted {
		font-size: 13px;
		color: var(--color-text-tertiary);
		text-align: center;
	}

	.text:disabled,
	.text-muted:disabled {
		opacity: 0.5;
	}
</style>
