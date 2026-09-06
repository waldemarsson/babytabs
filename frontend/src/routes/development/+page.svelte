<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import { appDateString } from '#lib/app-timezone.js';
	import { buildNoteStates, type NoteState } from '#lib/development-notes.js';
	import { formatBirthDate } from '#lib/format.js';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import { getCurrentHousehold, type HouseholdBaby } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';
	import {
		buildLeapStates,
		leapOrigin,
		type LeapMark,
		type LeapState
	} from '#lib/leap-schedule.js';
	import { clearLeapMark, listLeapMarks, setLeapMark, type LeapMarkRecord } from '#lib/leaps.js';

	type Status = 'loading' | 'ready' | 'error';

	/**
	 * One row of the merged timeline. Notes and leaps interleave by date rather than living in two
	 * lists: they describe the same stretch of the same baby's life, and splitting them would put the
	 * leap that explains a bad week three screens from the note about what changed in it.
	 */
	type Row =
		{ kind: 'note'; on: string; note: NoteState } | { kind: 'leap'; on: string; leap: LeapState };

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let records: LeapMarkRecord[] = $state([]);
	let errorMessage = $state('');
	let pendingLeap: number | null = $state(null);
	let markError = $state('');

	const now = new Date();

	$effect(() => {
		requireOnboardedBaby()
			.then(async (resolved) => {
				if (!resolved) return;
				baby = resolved;
				// The baby the guard returns carries no due date, so the household read supplies it —
				// and it is already cached, so this costs no extra round trip in practice.
				const household = await getCurrentHousehold();
				const full = household?.babies.find((candidate) => candidate.id === resolved.id);
				if (full) baby = full;
				records = await listLeapMarks(resolved.id);
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	const marks = $derived(
		Object.fromEntries(records.map((record) => [record.leapNumber, record.mark])) as Partial<
			Record<number, LeapMark>
		>
	);

	// `$derived.by` for the narrowing reason documented on the Today route: `baby` is assigned only
	// inside the effect above, so a bare truthy check here narrows against its `null` initialiser.
	const origin = $derived.by(() => {
		const current = baby;
		return current ? leapOrigin(current.birthDate, current.dueDate) : null;
	});

	const noteStates = $derived.by(() => {
		const from = origin;
		return from ? buildNoteStates(from, appDateString(now)) : [];
	});

	const leapStates = $derived.by(() => {
		const from = origin;
		return from ? buildLeapStates(from, marks, appDateString(now)) : [];
	});

	/** The one note current today, or null before the first anchor and after the last. */
	const currentRow = $derived(noteStates.find((state) => state.status === 'current') ?? null);

	function leapIsPast(leap: LeapState): boolean {
		return leap.status === 'past' || leap.status === 'completed';
	}

	function leapIsRunning(leap: LeapState): boolean {
		return leap.status === 'ongoing' || leap.status === 'inProgress';
	}

	const upcomingRows = $derived.by<Row[]>(() => [
		...noteStates
			.filter((note) => note.status === 'upcoming')
			.map((note): Row => ({ kind: 'note', on: note.startsOn, note })),
		...leapStates
			.filter((leap) => leap.status === 'upcoming')
			.map((leap): Row => ({ kind: 'leap', on: leap.startsOn, leap }))
	]);

	const pastRows = $derived.by<Row[]>(() => [
		...noteStates
			.filter((note) => note.status === 'past')
			.map((note): Row => ({ kind: 'note', on: note.startsOn, note })),
		...leapStates.filter(leapIsPast).map((leap): Row => ({ kind: 'leap', on: leap.startsOn, leap }))
	]);

	const runningLeaps = $derived(leapStates.filter(leapIsRunning));

	/** Ascending for what is coming, descending for what is behind — nearest to today reads first. */
	const upcoming = $derived([...upcomingRows].sort((a, b) => a.on.localeCompare(b.on)));
	const past = $derived([...pastRows].sort((a, b) => b.on.localeCompare(a.on)));

	/**
	 * Past the last anchor with nothing left to show: a finished list rather than a blank screen.
	 *
	 * A still-running leap suppresses it. Leap 10 has no computed end and closes only by a mark, so it
	 * outlives the catalogue — and "past the last note" printed directly above a populated Now section
	 * is two true statements that read as a contradiction.
	 */
	const allDone = $derived(
		noteStates.length > 0 &&
			currentRow === null &&
			upcomingRows.length === 0 &&
			runningLeaps.length === 0
	);

	function noteCopy(state: NoteState) {
		const notes = t().development.notes;
		return notes[state.note.key as keyof typeof notes];
	}

	function noteLabel(state: NoteState): string {
		// From the entry's own unit and value — see `development-notes.ts` on why this never comes
		// from `formatBabyAge`.
		return state.note.unit === 'week'
			? t().development.weekLabel(state.note.value)
			: t().development.monthLabel(state.note.value);
	}

	function leapCopy(leap: LeapState) {
		return t().leaps.catalogue[
			`leap${leap.number}` as keyof ReturnType<typeof t>['leaps']['catalogue']
		];
	}

	function rangeFor(leap: LeapState): string {
		return leap.endsOn === null
			? t().leaps.overview.openEndedRange(formatBirthDate(leap.startsOn))
			: t().leaps.overview.dateRange(formatBirthDate(leap.startsOn), formatBirthDate(leap.endsOn));
	}

	function markedByFor(leapNumber: number): string | null {
		const name = records.find((record) => record.leapNumber === leapNumber)?.markedByName;
		return name ? t().leaps.overview.markedBy(name) : null;
	}

	/** Cycles a leap through the two marks and back to derived, so one control covers all three
	 *  states rather than three buttons per row on a phone-width list. */
	async function cycleMark(leap: LeapState): Promise<void> {
		if (!baby || pendingLeap !== null) return;
		pendingLeap = leap.number;
		markError = '';
		try {
			if (leap.status === 'inProgress') {
				await setLeapMark(baby.id, leap.number, 'completed');
			} else if (leap.status === 'completed') {
				await clearLeapMark(baby.id, leap.number);
			} else {
				await setLeapMark(baby.id, leap.number, 'inProgress');
			}
			records = await listLeapMarks(baby.id);
		} catch {
			markError = t().leaps.actions.saveError;
		} finally {
			pendingLeap = null;
		}
	}

	function actionLabelFor(leap: LeapState): string {
		if (leap.status === 'inProgress') return t().leaps.actions.markCompleted;
		if (leap.status === 'completed') return t().leaps.actions.clearMark;
		return t().leaps.actions.markInProgress;
	}

	function goBack(): void {
		goto(resolve('/'));
	}

	function goToBaby(): void {
		if (baby) goto(resolve('/settings/babies/[babyId]', { babyId: baby.id }));
	}
</script>

{#snippet leapCard(leap: LeapState)}
	<li class={['leap-row', leap.status]}>
		<div class="row-head">
			<span class="kicker">{t().leaps.numbered(leap.number)}</span>
			<span class="row-status">{t().leaps.status[leap.status]}</span>
		</div>
		<h3 class="row-name">{leapCopy(leap).name}</h3>
		<p class="row-range">{rangeFor(leap)}</p>
		<p class="row-body">{leapCopy(leap).description}</p>
		<!-- Collapsed by default: ten leaps of full text would be a wall, and most of the list is not
		     the one you came to read. `details` rather than a state flag — the native element is
		     keyboard- and screen-reader-correct for free. -->
		<details class="row-detail">
			<summary>{t().leaps.overview.readMore}</summary>
			<p>{leapCopy(leap).detail}</p>
		</details>
		{#if markedByFor(leap.number)}
			<p class="row-marked-by">{markedByFor(leap.number)}</p>
		{/if}
		<button
			type="button"
			class="link-button"
			disabled={pendingLeap !== null}
			onclick={() => cycleMark(leap)}
		>
			{actionLabelFor(leap)}
		</button>
	</li>
{/snippet}

{#snippet noteLine(state: NoteState)}
	<!-- One line, not a card. 52 notes rendered in full would bury the ten leaps and the one entry
	     that is actually current — peeking ahead should be possible without being the point. -->
	<li class="note-line">
		<span class="note-age">{noteLabel(state)}</span>
		<span class="note-name">{noteCopy(state).name}</span>
	</li>
{/snippet}

{#if status !== 'loading'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().development.title} onback={goBack} />

			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{:else}
				<p class="disclaimer">{t().development.overview.disclaimer}</p>

				<!-- The timeline is counted from the due date. Without one it is knowingly approximate
				     for a baby born early, so the screen says so and offers the fix rather than
				     presenting a confident wrong date. -->
				{#if baby && baby.dueDate === null}
					<div class="fallback-note">
						<span>{t().leaps.overview.birthDateFallback}</span>
						<button type="button" class="link-button" onclick={goToBaby}>
							{t().leaps.overview.addDueDate}
						</button>
					</div>
				{/if}

				{#if markError}
					<p role="alert" class="error">{markError}</p>
				{/if}

				{#if allDone}
					<div class="all-done">
						<div class="all-done-title">{t().development.overview.allDoneTitle}</div>
						<div class="all-done-subtitle">{t().development.overview.allDoneSubtitle}</div>
					</div>
				{/if}

				{#if currentRow || runningLeaps.length > 0}
					<h2 class="section">{t().development.overview.now}</h2>
					<ol class="rows">
						{#if currentRow}
							<li class="note-card">
								<span class="kicker">{noteLabel(currentRow)}</span>
								<h3 class="row-name">{noteCopy(currentRow).name}</h3>
								<p class="row-body">{noteCopy(currentRow).body}</p>
							</li>
						{/if}
						{#each runningLeaps as leap (leap.number)}
							{@render leapCard(leap)}
						{/each}
					</ol>
				{/if}

				{#if upcoming.length > 0}
					<h2 class="section">{t().development.overview.upcoming}</h2>
					<ol class="rows">
						{#each upcoming as row (row.kind === 'note' ? row.note.note.key : `leap${row.leap.number}`)}
							{#if row.kind === 'note'}
								{@render noteLine(row.note)}
							{:else}
								{@render leapCard(row.leap)}
							{/if}
						{/each}
					</ol>
				{/if}

				{#if past.length > 0}
					<h2 class="section">{t().development.overview.past}</h2>
					<ol class="rows">
						{#each past as row (row.kind === 'note' ? row.note.note.key : `leap${row.leap.number}`)}
							{#if row.kind === 'note'}
								{@render noteLine(row.note)}
							{:else}
								{@render leapCard(row.leap)}
							{/if}
						{/each}
					</ol>
				{/if}

				<!-- Careful about what it credits: the two sources set the key ages, and the weeks
				     between them are this app's own reading. Saying so is the whole point of the line. -->
				<p class="source-note">
					{t().development.overview.sourceNote}
					{t().development.overview.sourceOwnWords}
				</p>
			{/if}
		</div>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 12px;
		padding: 0 20px 40px;
	}

	.disclaimer {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.fallback-note {
		background: var(--color-surface-alt);
		border-radius: 16px;
		padding: 12px 14px;
		display: flex;
		flex-direction: column;
		gap: 4px;
		font-size: 13px;
		color: var(--color-text-secondary);
	}

	.all-done {
		text-align: center;
		padding: 16px 0;
	}

	.all-done-title {
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.all-done-subtitle {
		font-size: 13px;
		color: var(--color-text-secondary);
		margin-top: 4px;
	}

	.section {
		font-size: 11px;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--color-text-tertiary);
		margin: 10px 0 0;
	}

	.rows {
		list-style: none;
		margin: 0;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 8px;
	}

	.note-card {
		background: var(--color-surface);
		border: 1.5px solid var(--color-sage-tint-border);
		border-radius: 20px;
		padding: 14px;
	}

	.note-line {
		display: flex;
		align-items: baseline;
		gap: 10px;
		padding: 7px 2px;
		border-bottom: 1px solid var(--color-divider);
		font-size: 13px;
	}

	.note-age {
		flex: 0 0 74px;
		font-size: 11px;
		color: var(--color-text-tertiary);
		font-variant-numeric: tabular-nums;
	}

	.note-name {
		color: var(--color-text-secondary);
	}

	.leap-row {
		background: var(--color-surface-alt);
		border-radius: 20px;
		padding: 14px;
	}

	/* Past and completed leaps stay legible but recede — the list is a timeline, and most of it is
	   behind you by the time it is worth reading. */
	.leap-row.past,
	.leap-row.completed {
		opacity: 0.62;
	}

	.leap-row.ongoing,
	.leap-row.inProgress {
		border: 1.5px solid var(--color-sage);
	}

	.row-head {
		display: flex;
		align-items: baseline;
		justify-content: space-between;
		gap: 10px;
	}

	.kicker {
		font-size: 11px;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--color-sage);
	}

	.row-status {
		font-size: 11px;
		color: var(--color-text-secondary);
	}

	.row-name {
		font-size: 16px;
		font-weight: 700;
		color: var(--color-text-primary);
		margin: 4px 0 0;
	}

	.row-range {
		font-size: 12px;
		color: var(--color-text-secondary);
		margin: 2px 0 0;
	}

	.row-body {
		font-size: 13px;
		line-height: 1.45;
		color: var(--color-text-secondary);
		margin: 6px 0 0;
	}

	.row-marked-by {
		font-size: 11px;
		color: var(--color-text-secondary);
		margin: 6px 0 0;
	}

	.row-detail {
		margin-top: 8px;
	}

	.row-detail summary {
		font-size: 13px;
		font-weight: 600;
		color: var(--color-sage);
		cursor: pointer;
		list-style: none;
	}

	.row-detail summary::-webkit-details-marker {
		display: none;
	}

	.row-detail summary::after {
		content: ' ›';
	}

	.row-detail[open] summary::after {
		content: ' ⌄';
	}

	.row-detail p {
		font-size: 13px;
		line-height: 1.5;
		color: var(--color-text-secondary);
		margin: 8px 0 0;
	}

	.source-note {
		font-size: 12px;
		line-height: 1.5;
		color: var(--color-text-secondary);
		margin: 8px 0 0;
	}

	.link-button {
		background: none;
		border: none;
		padding: 6px 0 0;
		font-family: inherit;
		font-size: 13px;
		font-weight: 600;
		color: var(--color-sage);
		cursor: pointer;
	}

	.link-button:disabled {
		opacity: 0.6;
		cursor: default;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
