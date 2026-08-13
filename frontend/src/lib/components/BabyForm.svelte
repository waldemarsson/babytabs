<script lang="ts">
	import Button from './Button.svelte';
	import TextField from './TextField.svelte';
	import type { AvatarColor } from '#lib/households.js';
	import { appDateParts, appDateString } from '#lib/app-timezone.js';
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		name: string;
		birthDate: string;
		avatarColor: AvatarColor;
		onSubmit: (values: { name: string; birthDate: string; avatarColor: AvatarColor }) => void;
		submitLabel: string;
		pending: boolean;
		/** Optional API/network error banner shown above the submit button (birth-date validity is
		 *  handled internally via `dateError` below). */
		errorMessage?: string;
	}

	let {
		name = $bindable(),
		birthDate = $bindable(),
		avatarColor = $bindable(),
		onSubmit,
		submitLabel,
		pending,
		errorMessage = ''
	}: Props = $props();

	const AVATAR_COLORS: { value: AvatarColor; hex: string; ring: string }[] = [
		{ value: 'sage', hex: '#8fb8a8', ring: 'rgba(143,184,168,0.3)' },
		{ value: 'peach', hex: '#e3a072', ring: 'rgba(227,160,114,0.3)' },
		{ value: 'blue', hex: '#8aa6d9', ring: 'rgba(138,166,217,0.3)' },
		{ value: 'lavender', hex: '#c99bd6', ring: 'rgba(201,155,214,0.3)' }
	];

	// Every "today" here is the Stockholm calendar date, not the device's — the same day the
	// backend validates a birth date against.
	const mountedAt = new Date();
	const todayDate = appDateString(mountedAt);
	const today = appDateParts(mountedAt);

	function parseBirthDate(value: string): { day: number; month: number; year: number } {
		const [y, m, d] = value.split('-').map(Number);
		return {
			year: y ?? today.year,
			month: m ?? today.month,
			day: d ?? today.day
		};
	}

	// day/month/year are this component's real state — `birthDate` is derived from them and
	// written back into the bindable prop below, mirroring the segmented-select UX this was
	// extracted from (`onboarding/baby/+page.svelte`). Parsed once at creation from the initial
	// bound value; the parent is expected to set an initial `birthDate` before mounting this form
	// (both the onboarding Add-baby and settings Edit-baby callers do) rather than reassign it
	// from outside afterward.
	const initial = parseBirthDate(birthDate);
	let day = $state(initial.day);
	let month = $state(initial.month);
	let year = $state(initial.year);

	const EARLIEST_YEAR = today.year - 20;
	const MONTHS = Array.from({ length: 12 }, (_, i) => i + 1);
	const YEARS = Array.from({ length: today.year - EARLIEST_YEAR + 1 }, (_, i) => today.year - i);

	// Days in the selected month — the day-0 trick, driven entirely by the two bound values. Not a
	// current-date derivation, so it needs no zone of its own.
	const maxDay = $derived(new Date(year, month, 0).getDate());
	const days = $derived(Array.from({ length: maxDay }, (_, i) => i + 1));

	// Day options shrink with the chosen month/year (e.g. Feb); keep the selection in range.
	$effect(() => {
		if (day > maxDay) day = maxDay;
	});

	function toIsoDate(year: number, month: number, day: number): string {
		return `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
	}

	$effect(() => {
		birthDate = toIsoDate(year, month, day);
	});

	// Compared as `YYYY-MM-DD` strings, which sort correctly and involve no instant — so the bound
	// this rejects on is exactly the Stockholm date the backend validates against, never a device
	// day that could be one ahead of it.
	const dateError = $derived.by(() => {
		if (toIsoDate(year, month, day) > todayDate) {
			return t().onboarding.baby.birthDateFutureError;
		}
		return null;
	});

	const swatchColor = $derived(
		AVATAR_COLORS.find((c) => c.value === avatarColor)?.hex ?? 'var(--color-sage)'
	);
	const valid = $derived(name.trim().length > 0 && dateError === null);

	function submit(event: SubmitEvent): void {
		event.preventDefault();
		if (!valid) return;
		onSubmit({ name: name.trim(), birthDate, avatarColor });
	}
</script>

<form class="baby-form" onsubmit={submit}>
	<div class="avatar-preview" style:background={swatchColor}>
		{name.trim()[0]?.toUpperCase() ?? '?'}
	</div>

	<TextField
		id="baby-name"
		label={t().onboarding.baby.nameLabel}
		bind:value={name}
		required
		disabled={pending}
		autocomplete="off"
	/>

	<div class="field">
		<span class="field-label">{t().onboarding.baby.birthDateLabel}</span>
		<div class="birthdate" class:invalid={dateError !== null}>
			<select class="segment" bind:value={day} disabled={pending}>
				{#each days as d (d)}
					<option value={d}>{String(d).padStart(2, '0')}</option>
				{/each}
			</select>
			<select class="segment" bind:value={month} disabled={pending}>
				{#each MONTHS as m (m)}
					<option value={m}>{String(m).padStart(2, '0')}</option>
				{/each}
			</select>
			<select class="segment year" bind:value={year} disabled={pending}>
				{#each YEARS as y (y)}
					<option value={y}>{y}</option>
				{/each}
			</select>
		</div>
		{#if dateError}
			<p class="field-error">{dateError}</p>
		{/if}
	</div>

	<div class="field">
		<span class="field-label">{t().onboarding.baby.avatarColorLabel}</span>
		<div class="swatches">
			{#each AVATAR_COLORS as c (c.value)}
				<button
					type="button"
					class="swatch"
					class:selected={avatarColor === c.value}
					style:background={c.hex}
					style:box-shadow={avatarColor === c.value ? `0 0 0 3px ${c.ring}` : 'none'}
					aria-label={t().onboarding.baby.avatarColorNames[c.value]}
					disabled={pending}
					onclick={() => (avatarColor = c.value)}
				></button>
			{/each}
		</div>
	</div>

	{#if errorMessage}
		<p role="alert" class="field-error">{errorMessage}</p>
	{/if}

	<div class="spacer"></div>
	<Button type="submit" disabled={!valid || pending} {pending}>
		{submitLabel}
	</Button>
</form>

<style>
	.baby-form {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 14px;
	}

	.avatar-preview {
		width: 68px;
		height: 68px;
		border-radius: 999px;
		display: flex;
		align-items: center;
		justify-content: center;
		font-size: 26px;
		font-weight: 800;
		color: var(--color-sage-text-on);
		align-self: center;
		margin: 4px 0 8px;
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 6px;
	}

	.field-label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.birthdate {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 8px 12px;
		display: flex;
		align-items: center;
		justify-content: center;
		gap: 10px;
		border: 1.5px solid transparent;
	}

	.birthdate.invalid {
		border-color: var(--color-danger);
	}

	.segment {
		width: 4.4em;
		background: none;
		border: none;
		appearance: none;
		-webkit-appearance: none;
		font-family: inherit;
		font-size: 15px;
		font-weight: 600;
		color: var(--color-text-primary);
		text-align: center;
		text-align-last: center;
		padding: 10px 18px 10px 8px;
		border-radius: 10px;
		cursor: pointer;
		background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='10' height='6' viewBox='0 0 10 6'%3E%3Cpath d='M1 1l4 4 4-4' stroke='%23787d82' stroke-width='1.5' fill='none' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E");
		background-repeat: no-repeat;
		background-position: right 4px center;
	}

	.segment.year {
		width: 5.6em;
	}

	.segment:focus {
		outline: none;
		background-color: var(--color-surface-alt);
	}

	.field-error {
		font-size: 12.5px;
		color: var(--color-danger);
		margin: 0;
	}

	.swatches {
		display: flex;
		gap: 10px;
	}

	.swatch {
		width: 34px;
		height: 34px;
		border-radius: 999px;
		border: none;
		padding: 0;
		cursor: pointer;
	}

	.spacer {
		flex: 1;
	}
</style>
