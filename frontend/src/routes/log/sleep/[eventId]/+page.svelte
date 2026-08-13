<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import { editEvent } from '#lib/events.js';
	import {
		formatClockTime,
		formatDuration,
		toDatetimeLocalValue,
		fromDatetimeLocalValue
	} from '#lib/format.js';
	import { getCurrentHousehold, type HouseholdBaby } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'saved' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let startTime = $state('');
	let endTime = $state('');
	let initialStartTime = $state('');
	let initialEndTime = $state('');
	let note = $state('');
	let initialNotes = $state('');
	let savedStartTime = $state('');
	let savedEndTime = $state('');
	let savedDurationMinutes = $state(0);
	let errorMessage = $state('');

	$effect(() => {
		getMe()
			.then((result) => {
				if (!result) {
					goto(resolve('/login'));
					return;
				}
				if (needsOnboarding(result)) {
					goto(resolve('/onboarding'));
					return;
				}

				if (page.url.searchParams.get('kind') !== 'sleep') {
					goto(resolve('/'));
					return;
				}
				const startTimeParam = page.url.searchParams.get('startTime');
				const endTimeParam = page.url.searchParams.get('endTime');
				if (!startTimeParam) {
					goto(resolve('/'));
					return;
				}
				if (!endTimeParam) {
					goto(resolve('/log/sleep'));
					return;
				}

				initialStartTime = fromDatetimeLocalValue(toDatetimeLocalValue(startTimeParam));
				initialEndTime = fromDatetimeLocalValue(toDatetimeLocalValue(endTimeParam));
				startTime = toDatetimeLocalValue(startTimeParam);
				endTime = toDatetimeLocalValue(endTimeParam);
				initialNotes = page.url.searchParams.get('notes') ?? '';
				note = initialNotes;

				getCurrentHousehold()
					.then((household) => {
						if (!household) {
							goto(resolve('/onboarding/household'));
							return;
						}
						if (household.babies.length === 0) {
							goto(resolve('/onboarding/baby'));
							return;
						}

						baby = household.babies[household.babies.length - 1] ?? null;
						status = 'ready';
					})
					.catch(() => goto(resolve('/login')));
			})
			.catch(() => goto(resolve('/login')));
	});

	async function handleSave() {
		if (status === 'saving') return;
		if (!startTime || !endTime) return;
		const eventId = page.params.eventId;
		if (!eventId) {
			goto(resolve('/'));
			return;
		}

		const nextStartTime = fromDatetimeLocalValue(startTime);
		const nextEndTime = fromDatetimeLocalValue(endTime);
		const nextNotes = note.trim();
		const request: { startTime?: string; endTime?: string; notes?: string } = {};
		if (nextStartTime !== initialStartTime) request.startTime = nextStartTime;
		if (nextEndTime !== initialEndTime) request.endTime = nextEndTime;
		if (nextNotes !== initialNotes) request.notes = nextNotes;

		status = 'saving';
		errorMessage = '';
		try {
			const updated = await editEvent(eventId, request);
			if (updated.detail.kind !== 'sleep' || !updated.endTime) {
				goto(resolve('/'));
				return;
			}
			savedStartTime = updated.startTime;
			savedEndTime = updated.endTime;
			savedDurationMinutes = updated.detail.durationMinutes;
			status = 'saved';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}

	function handleBack() {
		goto(resolve('/'));
	}

	$effect(() => {
		if (status !== 'saved') return;
		const id = setTimeout(handleBack, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status !== 'loading' && baby}
	<div class={['screen', { 'saved-screen': status === 'saved' }]}>
		{#if status === 'saved'}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().log.sleep.savedTitle}
				subtitle={t().log.sleep.saved(
					formatDuration(savedDurationMinutes * 60_000),
					formatClockTime(savedStartTime),
					formatClockTime(savedEndTime)
				)}
				onBackToToday={handleBack}
			/>
		{:else}
			<PageHeader
				title={t().log.sleep.editTitle}
				context={t().log.nowContext(baby.name)}
				onback={handleBack}
			/>
			<label class="field">
				<span class="label">{t().log.sleep.startTimeLabel}</span>
				<input type="datetime-local" bind:value={startTime} disabled={status === 'saving'} />
			</label>
			<label class="field">
				<span class="label">{t().log.sleep.endTimeLabel}</span>
				<input type="datetime-local" bind:value={endTime} disabled={status === 'saving'} />
			</label>
			<label class="field">
				<span class="label">{t().log.diaper.noteLabel}</span>
				<input type="text" bind:value={note} disabled={status === 'saving'} />
			</label>
			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			<div class="spacer"></div>
			<Button onclick={handleSave} disabled={status === 'saving'} pending={status === 'saving'}
				>{t().common.save}</Button
			>
		{/if}
	</div>
{/if}

<style>
	.screen {
		padding: 24px 22px 40px;
		gap: 16px;
	}

	.screen.saved-screen {
		padding: 0;
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 6px;
	}

	.label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.field input {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 15px 16px;
		font-size: 15px;
		color: var(--color-text-primary);
		border: 1.5px solid transparent;
		width: 100%;
		max-width: 100%;
		min-width: 0;
		box-sizing: border-box;
	}

	/* WebKit sizes date inputs from their intrinsic content and ignores the author width until
	   appearance is reset, which pushed the control past the screen padding on iOS. */
	.field input[type='datetime-local'] {
		-webkit-appearance: none;
		appearance: none;
	}

	.field input:focus {
		outline: none;
		border-color: var(--color-sage);
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}

	.spacer {
		flex: 1;
	}
</style>
