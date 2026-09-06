<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import { appDateString } from '#lib/app-timezone.js';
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

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let records: LeapMarkRecord[] = $state([]);
	let errorMessage = $state('');
	let pendingLeap: number | null = $state(null);
	let markError = $state('');

	const now = new Date();

	/** Where the leap timings come from. Not a translated string — the same page serves both
	 *  locales, and duplicating a URL across dictionaries only invites the two to drift. */
	const SOURCE_URL = 'https://www.babyhjalp.se/utvecklingssprang/';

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
	// inside the effect below, so a bare truthy check here narrows against its `null` initialiser.
	const states = $derived.by(() => {
		const current = baby;
		if (!current) return [];
		return buildLeapStates(
			leapOrigin(current.birthDate, current.dueDate),
			marks,
			appDateString(now)
		);
	});

	const allPassed = $derived(
		states.length > 0 &&
			states.every((state) => state.status === 'past' || state.status === 'completed')
	);

	function catalogueFor(leap: LeapState) {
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

{#if status !== 'loading'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().leaps.title} onback={goBack} />

			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{:else}
				<p class="disclaimer">{t().leaps.disclaimer}</p>

				<!-- Leaps are counted from the due date. Without one the whole list is knowingly
				     approximate for a baby born early, so the screen says so and offers the fix
				     rather than presenting a confident wrong date. -->
				{#if baby && baby.dueDate === null}
					<div class="fallback-note">
						<span>{t().leaps.overview.birthDateFallback}</span>
						<button type="button" class="link-button" onclick={goToBaby}>
							{t().leaps.overview.addDueDate}
						</button>
					</div>
				{/if}

				{#if allPassed}
					<div class="all-passed">
						<div class="all-passed-title">{t().leaps.overview.allPassedTitle}</div>
						<div class="all-passed-subtitle">{t().leaps.overview.allPassedSubtitle}</div>
					</div>
				{/if}

				{#if markError}
					<p role="alert" class="error">{markError}</p>
				{/if}

				<ol class="leap-list">
					{#each states as leap (leap.number)}
						<li class={['leap-row', leap.status]}>
							<div class="leap-row-head">
								<span class="leap-number">{t().leaps.numbered(leap.number)}</span>
								<span class="leap-status">{t().leaps.status[leap.status]}</span>
							</div>
							<h2 class="leap-name">{catalogueFor(leap).name}</h2>
							<p class="leap-range">{rangeFor(leap)}</p>
							<p class="leap-description">{catalogueFor(leap).description}</p>
							<!-- Collapsed by default: ten leaps of full text would be a wall, and most of
							     the list is not the one you came to read. `details` rather than a state
							     flag — the native element is keyboard- and screen-reader-correct for
							     free. -->
							<details class="leap-detail">
								<summary>{t().leaps.overview.readMore}</summary>
								<p>{catalogueFor(leap).detail}</p>
							</details>
							{#if markedByFor(leap.number)}
								<p class="leap-marked-by">{markedByFor(leap.number)}</p>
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
					{/each}
				</ol>

				<p class="source-note">
					{t().leaps.overview.sourceNote}
					<a href={SOURCE_URL} target="_blank" rel="noopener noreferrer">
						{t().leaps.overview.sourceLink}
					</a>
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

	.all-passed {
		text-align: center;
		padding: 16px 0;
	}

	.all-passed-title {
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.all-passed-subtitle {
		font-size: 13px;
		color: var(--color-text-secondary);
		margin-top: 4px;
	}

	.leap-list {
		list-style: none;
		margin: 0;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 10px;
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

	.leap-row-head {
		display: flex;
		align-items: baseline;
		justify-content: space-between;
		gap: 10px;
	}

	.leap-number {
		font-size: 11px;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--color-sage);
	}

	.leap-status {
		font-size: 11px;
		color: var(--color-text-secondary);
	}

	.leap-name {
		font-size: 16px;
		font-weight: 700;
		color: var(--color-text-primary);
		margin: 4px 0 0;
	}

	.leap-range {
		font-size: 12px;
		color: var(--color-text-secondary);
		margin: 2px 0 0;
	}

	.leap-description {
		font-size: 13px;
		line-height: 1.4;
		color: var(--color-text-secondary);
		margin: 6px 0 0;
	}

	.leap-marked-by {
		font-size: 11px;
		color: var(--color-text-secondary);
		margin: 6px 0 0;
	}

	.leap-detail {
		margin-top: 8px;
	}

	.leap-detail summary {
		font-size: 13px;
		font-weight: 600;
		color: var(--color-sage);
		cursor: pointer;
		list-style: none;
	}

	.leap-detail summary::-webkit-details-marker {
		display: none;
	}

	.leap-detail summary::after {
		content: ' ›';
	}

	.leap-detail[open] summary::after {
		content: ' ⌄';
	}

	.leap-detail p {
		font-size: 13px;
		line-height: 1.5;
		color: var(--color-text-secondary);
		margin: 8px 0 0;
	}

	.source-note {
		font-size: 12px;
		line-height: 1.5;
		color: var(--color-text-secondary);
		margin: 4px 0 0;
	}

	.source-note a {
		color: var(--color-sage);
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
