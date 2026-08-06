<script lang="ts">
	import type { HTMLInputAttributes } from 'svelte/elements';

	interface Props {
		id: string;
		label: string;
		type?: string;
		value: string;
		placeholder?: string;
		disabled?: boolean;
		required?: boolean;
		autocomplete?: HTMLInputAttributes['autocomplete'];
		/** Which on-screen keyboard to raise — `numeric` for digit-only fields like a login code. */
		inputmode?: HTMLInputAttributes['inputmode'];
	}

	let {
		id,
		label,
		type = 'text',
		value = $bindable(''),
		placeholder,
		disabled = false,
		required = false,
		autocomplete,
		inputmode
	}: Props = $props();
</script>

<div class="field">
	<label for={id}>{label}</label>
	<input {id} {type} bind:value {placeholder} {disabled} {required} {autocomplete} {inputmode} />
</div>

<style>
	.field {
		display: flex;
		flex-direction: column;
		gap: 6px;
		width: 100%;
	}

	label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	input {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 15px 16px;
		font-size: 15px;
		color: var(--color-text-primary);
		border: 1.5px solid transparent;
		width: 100%;
	}

	input::placeholder {
		color: var(--color-text-tertiary);
	}

	input:focus {
		outline: none;
		border-color: var(--color-sage);
	}

	input:disabled {
		opacity: 0.6;
	}
</style>
