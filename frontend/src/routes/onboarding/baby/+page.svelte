<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import TextField from '$lib/components/TextField.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import { addBaby } from '$lib/babies';
	import { getCurrentHousehold, type AvatarColor } from '$lib/households';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	const AVATAR_COLORS: { value: AvatarColor; hex: string; ring: string }[] = [
		{ value: 'sage', hex: '#8fb8a8', ring: 'rgba(143,184,168,0.3)' },
		{ value: 'peach', hex: '#e3a072', ring: 'rgba(227,160,114,0.3)' },
		{ value: 'blue', hex: '#8aa6d9', ring: 'rgba(138,166,217,0.3)' },
		{ value: 'lavender', hex: '#c99bd6', ring: 'rgba(201,155,214,0.3)' }
	];

	const today = new Date();
	const EARLIEST_YEAR = today.getFullYear() - 20;
	const MONTHS = Array.from({ length: 12 }, (_, i) => i + 1);
	const YEARS = Array.from(
		{ length: today.getFullYear() - EARLIEST_YEAR + 1 },
		(_, i) => today.getFullYear() - i
	);

	let status: Status = $state('loading');
	let name = $state('');
	let day = $state(today.getDate());
	let month = $state(today.getMonth() + 1);
	let year = $state(today.getFullYear());
	let avatarColor: AvatarColor = $state('sage');
	let errorMessage = $state('');

	const maxDay = $derived(new Date(year, month, 0).getDate());
	const days = $derived(Array.from({ length: maxDay }, (_, i) => i + 1));

	// Day options shrink with the chosen month/year (e.g. Feb); keep the selection in range.
	$effect(() => {
		if (day > maxDay) day = maxDay;
	});

	const dateError = $derived.by(() => {
		const candidate = new Date(year, month - 1, day);
		if (candidate.getTime() > today.getTime()) {
			return t().onboarding.baby.birthDateFutureError;
		}
		return null;
	});

	$effect(() => {
		getMe()
			.then((me) => {
				if (!me) {
					goto(resolve('/login'));
					return;
				}
				if (needsOnboarding(me)) {
					goto(resolve('/onboarding'));
					return;
				}

				getCurrentHousehold()
					.then((household) => {
						if (!household) {
							goto(resolve('/onboarding/household'));
							return;
						}
						if (household.babies.length > 0) {
							goto(resolve('/'));
							return;
						}

						status = 'ready';
					})
					.catch((err) => {
						errorMessage = err instanceof Error ? err.message : String(err);
						status = 'error';
					});
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	const swatchColor = $derived(
		AVATAR_COLORS.find((c) => c.value === avatarColor)?.hex ?? 'var(--color-sage)'
	);
	const valid = $derived(name.trim().length > 0 && dateError === null);

	async function submit(event: SubmitEvent) {
		event.preventDefault();
		if (!valid) return;
		status = 'saving';
		errorMessage = '';

		const birthDate = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
		try {
			await addBaby(name.trim(), birthDate, avatarColor);
			goto(resolve('/onboarding/invite'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}
</script>

{#if status !== 'loading'}
	<div class="screen">
		<form class="content" onsubmit={submit}>
			<div class="copy">
				<h1>{t().onboarding.baby.title}</h1>
				<p>{t().onboarding.baby.subtitle}</p>
			</div>

			<div class="avatar-preview" style:background={swatchColor}>
				{name.trim()[0]?.toUpperCase() ?? '?'}
			</div>

			<TextField
				id="baby-name"
				label={t().onboarding.baby.nameLabel}
				bind:value={name}
				required
				autocomplete="off"
			/>

			<div class="field">
				<span class="field-label">{t().onboarding.baby.birthDateLabel}</span>
				<div class="birthdate" class:invalid={dateError !== null}>
					<select class="segment" bind:value={day}>
						{#each days as d (d)}
							<option value={d}>{String(d).padStart(2, '0')}</option>
						{/each}
					</select>
					<select class="segment" bind:value={month}>
						{#each MONTHS as m (m)}
							<option value={m}>{String(m).padStart(2, '0')}</option>
						{/each}
					</select>
					<select class="segment year" bind:value={year}>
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
							onclick={() => (avatarColor = c.value)}
						></button>
					{/each}
				</div>
			</div>

			{#if status === 'error'}
				<p role="alert" class="field-error">{errorMessage}</p>
			{/if}

			<div class="spacer"></div>
			<Button type="submit" disabled={!valid || status === 'saving'}>
				{status === 'saving' ? t().common.loading : t().onboarding.baby.submit}
			</Button>
		</form>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 14px;
		padding: 70px 22px 40px;
	}

	.copy h1 {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin: 0 0 4px;
	}

	.copy p {
		font-size: 14px;
		color: var(--color-text-secondary);
		margin: 0;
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
