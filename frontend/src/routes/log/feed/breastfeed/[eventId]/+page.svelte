<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import {
		MAX_SEGMENTS,
		summarizeSegments,
		toEditableSegments,
		toRequestSegments,
		validateSegments,
		type EditableSegment,
		type SegmentValidationError
	} from '#lib/breastfeed-segments.js';
	import { editEvent, getEvents, type BreastSideName, type EventResponse } from '#lib/events.js';
	import { formatClockTime, formatDuration, fromDatetimeLocalValue } from '#lib/format.js';
	import { getCurrentHousehold, type HouseholdBaby } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'saved' | 'error';

	// Typed through the generic rather than an annotation: with `let status: Status = $state(...)`
	// TypeScript narrows the variable to its initializer literal, and the `$derived` below then
	// reads as a comparison between `'loading'` and `'saving'` that can never be true.
	let status = $state<Status>('loading');
	let baby: HouseholdBaby | null = $state(null);
	let segments: EditableSegment[] = $state([]);
	let initialSegments = $state('');
	let note = $state('');
	let initialNotes = $state('');
	let savedStartTime = $state('');
	let savedEndTime = $state('');
	let savedDurationMinutes = $state(0);
	let errorMessage = $state('');

	const summary = $derived(summarizeSegments(segments));
	const validationError = $derived(validateSegments(segments));

	// Save is blocked, not merely warned about: every rule here is one the service also enforces, so
	// letting the request through would only trade an inline message for a round trip and a 422.
	const canSave = $derived(status !== 'saving' && validationError === null);

	function validationMessage(error: SegmentValidationError): string {
		const errors = t().log.breastfeed.errors;
		const position = (error.index ?? 0) + 1;
		switch (error.rule) {
			case 'empty':
				return errors.empty;
			case 'over-max':
				return errors.overMax(MAX_SEGMENTS);
			case 'incomplete':
				return errors.incomplete(position);
			case 'ends-before-start':
				return errors.endsBeforeStart(position);
			case 'overlapping':
				return errors.overlapping(position);
		}
	}

	/** Serialized form of the rows, for the same "only send what changed" comparison the other edit
	 *  screens do with their scalar fields. */
	function serialize(rows: EditableSegment[]): string {
		return JSON.stringify(rows);
	}

	function loadFrom(event: EventResponse): boolean {
		if (event.detail.kind !== 'breastfeed') return false;

		segments = toEditableSegments(event.detail.segments);
		initialSegments = serialize(segments);
		initialNotes = event.notes ?? '';
		note = initialNotes;
		return true;
	}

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

				const eventId = page.params.eventId;
				const date = page.url.searchParams.get('date');
				if (!eventId || !date) {
					goto(resolve('/'));
					return;
				}

				getCurrentHousehold()
					.then(async (household) => {
						if (!household) {
							goto(resolve('/onboarding/household'));
							return;
						}
						if (household.babies.length === 0) {
							goto(resolve('/onboarding/baby'));
							return;
						}

						const currentBaby = household.babies[household.babies.length - 1] ?? null;
						if (!currentBaby) {
							goto(resolve('/'));
							return;
						}

						// The only edit screen that fetches rather than reading query params: a segment
						// list is far too large to round-trip through a URL.
						const events = await getEvents(currentBaby.id, date);
						const event = events.find((candidate) => candidate.id === eventId);
						if (!event) {
							goto(resolve('/'));
							return;
						}
						if (event.detail.kind === 'breastfeed' && event.detail.isActive) {
							goto(resolve('/log/feed/breastfeed'));
							return;
						}
						if (!loadFrom(event)) {
							goto(resolve('/'));
							return;
						}

						baby = currentBaby;
						status = 'ready';
					})
					.catch(() => goto(resolve('/login')));
			})
			.catch(() => goto(resolve('/login')));
	});

	function setSide(index: number, side: BreastSideName): void {
		segments = segments.map((segment, i) => (i === index ? { ...segment, side } : segment));
	}

	function removeSegment(index: number): void {
		segments = segments.filter((_, i) => i !== index);
	}

	function addSegment(): void {
		// The new row starts blank and on the side the session last used, which is the side a
		// forgotten segment is most likely to have been on. `validateSegments` reports it as
		// incomplete until both times are filled in, so it cannot be saved half-typed.
		const lastSide = segments[segments.length - 1]?.side ?? 'left';
		segments = [...segments, { side: lastSide, startedAt: '', endedAt: '' }];
	}

	async function handleSave() {
		if (!canSave) return;
		const eventId = page.params.eventId;
		if (!eventId) {
			goto(resolve('/'));
			return;
		}

		const nextNotes = note.trim();
		const request: Parameters<typeof editEvent>[1] = {};
		if (serialize(segments) !== initialSegments) request.segments = toRequestSegments(segments);
		if (nextNotes !== initialNotes) request.notes = nextNotes;

		status = 'saving';
		errorMessage = '';
		try {
			const updated = await editEvent(eventId, request);
			if (updated.detail.kind !== 'breastfeed' || !updated.endTime) {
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

	function windowLabel(): string {
		if (!summary.startedAt || !summary.endedAt) return '';
		return `${formatClockTime(fromDatetimeLocalValue(summary.startedAt))}–${formatClockTime(fromDatetimeLocalValue(summary.endedAt))}`;
	}
</script>

{#if status !== 'loading' && baby}
	<div class="screen" class:saved-screen={status === 'saved'}>
		{#if status === 'saved'}
			<SavedConfirmation
				accentColor="var(--color-peach)"
				tintBackground="rgba(227,160,114,0.18)"
				title={t().log.breastfeed.savedTitle}
				subtitle={t().log.sleep.saved(
					formatDuration(savedDurationMinutes * 60_000),
					formatClockTime(savedStartTime),
					formatClockTime(savedEndTime)
				)}
				onBackToToday={handleBack}
			/>
		{:else}
			<PageHeader
				title={t().log.breastfeed.editTitle}
				context={t().log.nowContext(baby.name)}
				onback={handleBack}
			/>

			<span class="label">{t().log.breastfeed.segmentsLabel}</span>
			<ul class="segments">
				{#each segments as segment, index (index)}
					<li class="segment">
						<div class="segment-head">
							<div class="sides" role="group" aria-label={t().log.breastfeed.segmentsLabel}>
								<button
									type="button"
									class="side"
									class:selected={segment.side === 'left'}
									aria-pressed={segment.side === 'left'}
									disabled={status === 'saving'}
									onclick={() => setSide(index, 'left')}
								>
									{t().today.breast.left}
								</button>
								<button
									type="button"
									class="side"
									class:selected={segment.side === 'right'}
									aria-pressed={segment.side === 'right'}
									disabled={status === 'saving'}
									onclick={() => setSide(index, 'right')}
								>
									{t().today.breast.right}
								</button>
							</div>
							<button
								type="button"
								class="remove"
								aria-label={t().log.breastfeed.removeSegment}
								disabled={status === 'saving'}
								onclick={() => removeSegment(index)}
							>
								×
							</button>
						</div>
						<div class="times">
							<label class="field">
								<span class="label">{t().log.breastfeed.segmentStartLabel}</span>
								<input
									type="datetime-local"
									bind:value={segment.startedAt}
									disabled={status === 'saving'}
								/>
							</label>
							<label class="field">
								<span class="label">{t().log.breastfeed.segmentEndLabel}</span>
								<input
									type="datetime-local"
									bind:value={segment.endedAt}
									disabled={status === 'saving'}
								/>
							</label>
						</div>
					</li>
				{/each}
			</ul>

			<button type="button" class="add" disabled={status === 'saving'} onclick={addSegment}>
				{t().log.breastfeed.addSegment}
			</button>

			<label class="field">
				<span class="label">{t().log.breastfeed.noteLabel}</span>
				<input type="text" bind:value={note} disabled={status === 'saving'} />
			</label>

			{#if validationError}
				<p role="alert" class="error">{validationMessage(validationError)}</p>
			{:else}
				<p class="summary">
					{t().log.breastfeed.summary(
						windowLabel(),
						formatDuration(summary.totalMinutes * 60_000),
						summary.leftMinutes,
						summary.rightMinutes
					)}
				</p>
			{/if}

			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}

			<div class="spacer"></div>
			<Button onclick={handleSave} disabled={!canSave} pending={status === 'saving'}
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

	.segments {
		list-style: none;
		margin: 0;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 12px;
	}

	.segment {
		display: flex;
		flex-direction: column;
		gap: 10px;
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 12px;
	}

	.segment-head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 10px;
	}

	.sides {
		display: flex;
		gap: 6px;
	}

	.side {
		border: 1.5px solid rgba(255, 255, 255, 0.16);
		background: transparent;
		color: var(--color-text-secondary);
		border-radius: var(--radius-pill);
		padding: 6px 14px;
		font-size: 13px;
		font-weight: 600;
		cursor: pointer;
	}

	.side.selected {
		border-color: var(--color-peach);
		color: var(--color-peach);
	}

	.side:disabled,
	.remove:disabled,
	.add:disabled {
		opacity: 0.6;
		cursor: default;
	}

	.remove {
		border: none;
		background: transparent;
		color: var(--color-text-tertiary);
		font-size: 22px;
		line-height: 1;
		padding: 0 6px;
		cursor: pointer;
	}

	/* A datetime-local renders as "08/05/2026, 08:00 AM" plus a picker icon — around 200px before it
	   starts clipping the time, which is the half that is actually being edited here. So the track
	   minimum is 200px, not the ~140px two-up would allow: on a phone that forces one field per row
	   (full width, nothing clipped), while a wider viewport still gets start and end side by side. */
	.times {
		display: grid;
		grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
		gap: 10px;
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 6px;
		min-width: 0;
	}

	.label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.field input {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 12px 14px;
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
		border-color: var(--color-peach);
	}

	/* Inside a segment card the surface colour would disappear into the card itself, so the inputs
	   drop back to the page background to stay legible as separate fields. */
	.segment .field input {
		background: var(--color-bg);
	}

	.add {
		align-self: flex-start;
		border: 1.5px dashed rgba(255, 255, 255, 0.2);
		background: transparent;
		color: var(--color-text-secondary);
		border-radius: var(--radius-pill);
		padding: 8px 16px;
		font-size: 13px;
		font-weight: 600;
		cursor: pointer;
	}

	.summary {
		font-size: 13px;
		color: var(--color-text-secondary);
		margin: 0;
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
