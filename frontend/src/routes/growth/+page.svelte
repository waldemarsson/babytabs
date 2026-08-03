<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { appDateString } from '$lib/app-timezone';
	import BackButton from '$lib/components/BackButton.svelte';
	import BreastfeedingChart from '$lib/components/BreastfeedingChart.svelte';
	import Button from '$lib/components/Button.svelte';
	import Spinner from '$lib/components/Spinner.svelte';
	import WeightChart from '$lib/components/WeightChart.svelte';
	import GrowthIcon from '$lib/components/icons/GrowthIcon.svelte';
	import { listBreastfeedingHistory, type BreastfeedingHistoryDays } from '$lib/breastfeeding';
	import type { BreastfeedingDay } from '$lib/breastfeeding-chart';
	import { requireOnboardedBaby } from '$lib/guard';
	import type { HouseholdBaby } from '$lib/households';
	import { listWeights, type Weight } from '$lib/weights';
	import { formatBirthDate } from '$lib/format';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'error';
	type WeightsStatus = 'loading' | 'ready' | 'error';
	type HistoryStatus = 'loading' | 'ready' | 'empty' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let errorMessage = $state('');

	// Oldest first, as returned by the backend — exactly the order the chart wants (left-to-right
	// oldest-to-newest).
	let weights: Weight[] = $state([]);
	let weightsStatus: WeightsStatus = $state('loading');
	let weightsErrorMessage = $state('');

	// Independent of the weight state above (AC6): a failure loading one metric must never hide
	// the other, so each gets its own status rather than sharing the page-level `status`.
	let historyDays: BreastfeedingHistoryDays = $state(30);
	let history: BreastfeedingDay[] = $state([]);
	let historyStatus: HistoryStatus = $state('loading');

	// Bumped on every history fetch (initial load and every range switch) so a slow, superseded
	// response can recognize it is stale and refuse to overwrite what a newer selection already
	// rendered.
	let historyRequestId = 0;

	$effect(() => {
		requireOnboardedBaby()
			.then(async (result) => {
				if (!result) return;
				baby = result;
				// Weights keep the pre-existing gate-until-loaded shape (only failure handling is
				// new: a rejected fetch no longer hides the whole screen, see `loadWeights`).
				await loadWeights(result.id);
				// The chart loads independently and does not block first paint on it.
				void loadHistory(result.id, historyDays);
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	async function loadWeights(babyId: string): Promise<void> {
		try {
			weights = await listWeights(babyId);
			weightsStatus = 'ready';
		} catch (err) {
			weightsErrorMessage = err instanceof Error ? err.message : String(err);
			weightsStatus = 'error';
		}
	}

	async function loadHistory(babyId: string, days: BreastfeedingHistoryDays): Promise<void> {
		const requestId = ++historyRequestId;
		historyStatus = 'loading';
		try {
			const result = await listBreastfeedingHistory(babyId, appDateString(new Date()), days);
			// A newer selection already started its own request while this one was in flight —
			// let that one (or its own success/failure) be the one that lands.
			if (requestId !== historyRequestId) return;
			history = result;
			historyStatus = result.every((day) => day.totalMinutes === 0) ? 'empty' : 'ready';
		} catch {
			if (requestId !== historyRequestId) return;
			historyStatus = 'error';
		}
	}

	function selectHistoryDays(days: BreastfeedingHistoryDays): void {
		if (!baby || historyDays === days) return;
		historyDays = days;
		void loadHistory(baby.id, days);
	}

	// Newest date first for the list; a stable sort keeps same-date entries in the order the
	// backend returned them (oldest-added first), so the list and the chart deliberately read in
	// opposite directions (see spec "Decisions taken").
	const weightsNewestFirst = $derived(
		[...weights].sort((a, b) =>
			a.measuredOn === b.measuredOn ? 0 : a.measuredOn < b.measuredOn ? 1 : -1
		)
	);

	function goBack(): void {
		goto(resolve('/'));
	}

	function goAdd(): void {
		goto(resolve('/growth/weight'));
	}

	function goEdit(weight: Weight): void {
		const query = new URLSearchParams({
			measuredOn: weight.measuredOn,
			grams: String(weight.grams)
		});
		goto(resolve(`/growth/weight/${weight.id}?${query.toString()}`));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen">
		<div class="content">
			<BackButton onclick={goBack} />
			<h1>{t().growth.title}</h1>

			{#if weightsStatus === 'error'}
				<p role="alert" class="error">{weightsErrorMessage}</p>
			{:else if weights.length === 0}
				<div class="empty-card">
					<GrowthIcon size={34} color="rgba(143,184,168,0.5)" />
					<div class="empty-title">{t().growth.empty.title}</div>
					<div class="empty-subtitle">{t().growth.empty.subtitle}</div>
				</div>
			{:else}
				<div class="chart-card">
					<WeightChart {weights} />
				</div>
			{/if}

			<Button onclick={goAdd}>{t().growth.addWeight}</Button>

			{#if weightsNewestFirst.length > 0}
				<div class="weight-list">
					{#each weightsNewestFirst as weight (weight.id)}
						<button class="weight-row" onclick={() => goEdit(weight)}>
							<span class="weight-date">{formatBirthDate(weight.measuredOn)}</span>
							<span class="weight-grams">{t().growth.weightGrams(weight.grams)}</span>
							<span class="chevron" aria-hidden="true">
								<svg width="8" height="14" viewBox="0 0 8 14">
									<path
										d="M1 1l6 6-6 6"
										stroke="var(--color-text-tertiary)"
										stroke-width="1.8"
										fill="none"
										stroke-linecap="round"
										stroke-linejoin="round"
									/>
								</svg>
							</span>
						</button>
					{/each}
				</div>
			{/if}

			<div class="breastfeeding-card">
				<div class="breastfeeding-header">
					<h2>{t().growth.breastfeeding.title}</h2>
					<div class="range-control" role="group" aria-label={t().growth.breastfeeding.title}>
						<button
							type="button"
							class="range-option"
							aria-pressed={historyDays === 7}
							onclick={() => selectHistoryDays(7)}
						>
							{t().growth.breastfeeding.range.sevenDays}
						</button>
						<button
							type="button"
							class="range-option"
							aria-pressed={historyDays === 30}
							onclick={() => selectHistoryDays(30)}
						>
							{t().growth.breastfeeding.range.thirtyDays}
						</button>
						<button
							type="button"
							class="range-option"
							aria-pressed={historyDays === 90}
							onclick={() => selectHistoryDays(90)}
						>
							{t().growth.breastfeeding.range.ninetyDays}
						</button>
					</div>
				</div>

				{#if historyStatus === 'loading'}
					<div class="breastfeeding-status">
						<Spinner />
						<span>{t().common.loading}</span>
					</div>
				{:else if historyStatus === 'error'}
					<p role="alert" class="error">{t().growth.breastfeeding.error}</p>
				{:else if historyStatus === 'empty'}
					<div class="breastfeeding-status">
						<span>{t().growth.breastfeeding.empty.subtitle}</span>
					</div>
				{:else}
					<BreastfeedingChart days={history} />
				{/if}
			</div>
		</div>
	</div>
{:else if status === 'error'}
	<div class="screen">
		<div class="content">
			<BackButton onclick={goBack} />
			<p role="alert" class="error">{errorMessage}</p>
		</div>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 18px;
		padding: 60px 20px 40px;
	}

	h1 {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin: 0;
	}

	.chart-card {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		padding: 16px;
	}

	.empty-card {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		padding: 22px;
		display: flex;
		flex-direction: column;
		align-items: center;
		text-align: center;
		gap: 4px;
	}

	.empty-title {
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.empty-subtitle {
		font-size: 13.5px;
		color: var(--color-text-secondary);
	}

	.weight-list {
		display: flex;
		flex-direction: column;
		gap: 10px;
	}

	.weight-row {
		background: var(--color-surface);
		border: none;
		border-radius: var(--radius-card);
		padding: 14px 16px;
		display: flex;
		align-items: center;
		gap: 10px;
		cursor: pointer;
		text-align: left;
		width: 100%;
		color: inherit;
	}

	.weight-date {
		font-size: 14.5px;
		font-weight: 600;
		color: var(--color-text-primary);
		flex: 1;
	}

	.weight-grams {
		font-size: 14px;
		color: var(--color-text-secondary);
		font-variant-numeric: tabular-nums;
	}

	.chevron {
		display: flex;
		flex-shrink: 0;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}

	.breastfeeding-card {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		padding: 16px;
		display: flex;
		flex-direction: column;
		gap: 12px;
	}

	.breastfeeding-header {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 10px;
		flex-wrap: wrap;
	}

	.breastfeeding-header h2 {
		font-size: 15.5px;
		font-weight: 700;
		color: var(--color-text-primary);
		margin: 0;
	}

	.range-control {
		display: flex;
		gap: 4px;
	}

	.range-option {
		background: none;
		border: 1px solid var(--color-surface-alt);
		border-radius: var(--radius-pill);
		padding: 4px 10px;
		font-size: 12px;
		font-weight: 600;
		color: var(--color-text-secondary);
		cursor: pointer;
	}

	.range-option[aria-pressed='true'] {
		background: var(--color-sage);
		border-color: var(--color-sage);
		color: var(--color-sage-text-on);
	}

	.breastfeeding-status {
		display: flex;
		align-items: center;
		justify-content: center;
		gap: 8px;
		padding: 24px 0;
		font-size: 13.5px;
		color: var(--color-text-secondary);
		text-align: center;
	}
</style>
