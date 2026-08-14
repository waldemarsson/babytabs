<script lang="ts">
	interface Props {
		checked: boolean;
		/** The visible label. Also the switch's accessible name — the control is one `<button>`
		 *  wrapping both, so there is nothing to associate and nothing to keep in sync. */
		label: string;
		/** Optional line under the label, for the dependency a switch has on another one. */
		hint?: string;
		disabled?: boolean;
		/** Reports the value the switch is *moving to*, so the caller never has to re-derive `!checked`
		 *  and can pass it straight to a save. */
		onchange: (checked: boolean) => void;
	}

	let { checked, label, hint, disabled = false, onchange }: Props = $props();
</script>

<!-- A real `<button role="switch">` rather than a styled checkbox: the whole row is the hit target
     (thumb-friendly at 320px), and `role="switch"` + `aria-checked` is what a screen reader reads
     as on/off instead of the "checkbox, checked" a checkbox would give. Keyboard activation comes
     free with the button element. -->
<button
	type="button"
	role="switch"
	class="toggle-row"
	aria-checked={checked}
	{disabled}
	onclick={() => onchange(!checked)}
>
	<span class="toggle-text">
		<span class="toggle-label">{label}</span>
		{#if hint}
			<span class="toggle-hint">{hint}</span>
		{/if}
	</span>
	<span class={['toggle-track', { on: checked }]} aria-hidden="true">
		<span class="toggle-thumb"></span>
	</span>
</button>

<style>
	.toggle-row {
		background: none;
		border: none;
		border-bottom: 1px solid var(--color-divider);
		padding: 16px 20px;
		display: flex;
		align-items: center;
		gap: 14px;
		width: 100%;
		text-align: left;
		color: inherit;
		cursor: pointer;
	}

	.toggle-row:last-child {
		border-bottom: none;
	}

	.toggle-row:disabled {
		cursor: default;
		opacity: 0.45;
	}

	.toggle-text {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 3px;
	}

	.toggle-label {
		font-size: 15px;
		font-weight: 600;
		color: var(--color-text-primary);
	}

	.toggle-hint {
		font-size: 12.5px;
		color: var(--color-text-secondary);
	}

	.toggle-track {
		flex-shrink: 0;
		width: 44px;
		height: 26px;
		border-radius: 999px;
		background: var(--color-divider);
		padding: 3px;
		box-sizing: border-box;
		transition: background 120ms ease;
	}

	.toggle-track.on {
		background: var(--color-sage);
	}

	.toggle-thumb {
		display: block;
		width: 20px;
		height: 20px;
		border-radius: 999px;
		background: #fff;
		transition: transform 120ms ease;
	}

	.toggle-track.on .toggle-thumb {
		transform: translateX(18px);
	}
</style>
