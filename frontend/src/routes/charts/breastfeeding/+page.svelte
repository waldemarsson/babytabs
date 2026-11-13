<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { appDateString } from '#lib/app-timezone.js';
	import {
		listBreastfeedingHistory,
		type BreastfeedingDay,
		type BreastfeedingHistoryDays
	} from '#lib/breastfeeding.js';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import ChartsTabs from '#lib/components/ChartsTabs.svelte';
	import DailyDurationChart from '#lib/components/DailyDurationChart.svelte';
	import Spinner from '#lib/components/Spinner.svelte';
	import { formatDuration } from '#lib/format.js';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import type { HouseholdBaby } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'error';
	type HistoryStatus = 'loading' | 'ready' | 'empty' | 'error';
	const historyRangeOptions: BreastfeedingHistoryDays[] = [7, 30, 90];

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let errorMessage = $state('');
	let historyDays: BreastfeedingHistoryDays = $state(30);
	let history: BreastfeedingDay[] = $state([]);
	let historyStatus: HistoryStatus = $state('loading');
	let historyRequestId = 0;

	$effect(() => {
		requireOnboardedBaby()
			.then(async (result) => {
				if (!result) return;
				baby = result;
				void loadHistory(result.id, historyDays);
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	async function loadHistory(babyId: string, days: BreastfeedingHistoryDays): Promise<void> {
		const requestId = ++historyRequestId;
		historyStatus = 'loading';
		try {
			const result = await listBreastfeedingHistory(babyId, appDateString(new Date()), days);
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

	function goBack(): void {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().charts.title} onback={goBack} />
			<ChartsTabs active="breastfeeding" />
			<div class="breastfeeding-card">
				<div class="breastfeeding-header">
					<h2>{t().charts.breastfeeding.title}</h2>
					<div class="range-control" role="group" aria-label={t().charts.breastfeeding.title}>
						{#each historyRangeOptions as days (days)}
							<button
								type="button"
								class="range-option"
								aria-pressed={historyDays === days}
								onclick={() => selectHistoryDays(days)}
							>
								{days === 7
									? t().charts.range.sevenDays
									: days === 30
										? t().charts.range.thirtyDays
										: t().charts.range.ninetyDays}
							</button>
						{/each}
					</div>
				</div>
				{#if historyStatus === 'loading'}
					<div class="breastfeeding-status"><Spinner /><span>{t().common.loading}</span></div>
				{:else if historyStatus === 'error'}
					<p role="alert" class="error">{t().charts.breastfeeding.error}</p>
				{:else if historyStatus === 'empty'}
					<div class="empty-state">
						<div class="empty-title">{t().charts.breastfeeding.empty.title}</div>
						<div class="empty-subtitle">{t().charts.breastfeeding.empty.subtitle}</div>
					</div>
				{:else}
					<DailyDurationChart
						days={history}
						ariaLabel={t().charts.breastfeeding.chartAriaLabel}
						formatBarDetail={(date, minutes) =>
							t().charts.breastfeeding.barDetail(date, formatDuration(minutes * 60_000))}
						formatYTick={(minutes) => t().duration.minutes(minutes)}
					/>
				{/if}
			</div>
		</div>
	</div>
{:else if status === 'error'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().charts.title} onback={goBack} />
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
		padding: 24px 20px 40px;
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
	.empty-state {
		padding: 22px 0;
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
	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
