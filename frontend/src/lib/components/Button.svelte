<script lang="ts">
	import type { Snippet } from 'svelte';
	import Spinner from './Spinner.svelte';

	interface Props {
		variant?: 'primary' | 'text' | 'text-muted' | 'danger';
		type?: 'button' | 'submit';
		disabled?: boolean;
		pending?: boolean;
		/** Full-width block button vs. an inline auto-sized one. Defaults to `true` for
		 *  `primary`/`danger` (the common case — form-submit/Leave/Delete-style buttons) and
		 *  `false` otherwise; pass explicitly to override (e.g. a per-row "Remove" danger action
		 *  that must stay inline within its row). */
		fullWidth?: boolean;
		onclick?: () => void;
		children: Snippet;
	}

	let {
		variant = 'primary',
		type = 'button',
		disabled = false,
		pending = false,
		fullWidth = variant === 'primary' || variant === 'danger',
		onclick,
		children
	}: Props = $props();
</script>

<button
	{type}
	class={[variant, { pending, 'full-width': fullWidth }]}
	disabled={disabled || pending}
	{onclick}
>
	<span class={{ 'sr-only': pending }}>
		{@render children()}
	</span>
	{#if pending}
		<Spinner />
	{/if}
</button>

<style>
	button {
		border: none;
		background: none;
		cursor: pointer;
		padding: 0;
		/* Centers the pending-state Spinner alongside the sr-only label. */
		display: flex;
		align-items: center;
		justify-content: center;
	}

	button:disabled {
		cursor: default;
	}

	.full-width {
		width: 100%;
	}

	.primary {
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

	.danger {
		background: var(--color-danger-bg);
		color: var(--color-danger);
		border: 1.5px solid var(--color-danger-border);
		border-radius: var(--radius-pill);
		padding: 14px 0;
		font-size: 14.5px;
		font-weight: 700;
	}

	.danger:not(.full-width) {
		padding: 8px 14px;
		font-size: 13px;
	}

	.danger:disabled {
		opacity: 0.5;
		border-color: var(--color-surface-alt);
		color: var(--color-text-tertiary);
	}

	button.pending:disabled {
		opacity: 0.85;
	}
</style>
