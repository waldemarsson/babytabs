<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Button from '#lib/components/Button.svelte';
	import ChartsTabs from '#lib/components/ChartsTabs.svelte';
	import WeightChart from '#lib/components/WeightChart.svelte';
	import GrowthIcon from '#lib/components/icons/GrowthIcon.svelte';
	import { formatBabyAgeOn, formatBirthDate } from '#lib/format.js';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import type { HouseholdBaby } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';
	import { buildWeightRows } from '#lib/weight-list.js';
	import { listWeights, type Weight } from '#lib/weights.js';

	type Status = 'loading' | 'ready' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	let errorMessage = $state('');
	let weights: Weight[] = $state([]);
	let weightsStatus: Status = $state('loading');
	let weightsErrorMessage = $state('');

	$effect(() => {
		requireOnboardedBaby()
			.then(async (result) => {
				if (!result) return;
				baby = result;
				await loadWeights(result.id);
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

	const weightRows = $derived(buildWeightRows(weights));

	function goBack(): void {
		goto(resolve('/'));
	}

	function goAdd(): void {
		goto(resolve('/charts/weight/new'));
	}

	function goEdit(weight: Weight): void {
		const query = new URLSearchParams({
			measuredOn: weight.measuredOn,
			grams: String(weight.grams)
		});
		// The route portion uses typed params; append the edit fields as a query string.
		goto(resolve('/charts/weight/[weightId]', { weightId: weight.id }) + '?' + query.toString());
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().charts.title} onback={goBack} />
			<ChartsTabs active="weight" />

			{#if weightsStatus === 'error'}
				<p role="alert" class="error">{weightsErrorMessage}</p>
			{:else if weights.length === 0}
				<div class="empty-card">
					<GrowthIcon size={34} color="rgba(143,184,168,0.5)" />
					<div class="empty-title">{t().charts.empty.title}</div>
					<div class="empty-subtitle">{t().charts.empty.subtitle}</div>
				</div>
			{:else}
				<div class="chart-card"><WeightChart {weights} /></div>
			{/if}

			<Button onclick={goAdd}>{t().charts.addWeight}</Button>

			{#if weightRows.length > 0}
				<div class="weight-list">
					{#each weightRows as { weight, deltaGrams } (weight.id)}
						{@const age = formatBabyAgeOn(baby.birthDate, weight.measuredOn)}
						<button class="weight-row" onclick={() => goEdit(weight)}>
							<span class="weight-when">
								<span class="weight-date">{formatBirthDate(weight.measuredOn)}</span>
								{#if age !== null}
									<span class="weight-age">{age}</span>
								{/if}
							</span>
							<span class="weight-grams">{t().charts.weightGrams(weight.grams)}</span>
							{#if deltaGrams !== null}
								<span class="weight-delta" class:loss={deltaGrams < 0}>
									{t().charts.weightDelta(deltaGrams)}
								</span>
							{/if}
						</button>
					{/each}
				</div>
			{/if}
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
	.chart-card,
	.empty-card,
	.weight-row {
		background: var(--color-surface);
		border-radius: var(--radius-card);
	}
	.chart-card {
		padding: 16px;
	}
	.empty-card {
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
	.empty-subtitle,
	.weight-grams {
		font-size: 13.5px;
		color: var(--color-text-secondary);
	}
	.weight-list {
		display: flex;
		flex-direction: column;
		gap: 10px;
	}
	.weight-row {
		border: none;
		padding: 14px 16px;
		display: flex;
		gap: 10px;
		cursor: pointer;
		text-align: left;
		width: 100%;
		color: inherit;
	}
	.weight-when {
		flex: 1;
		display: flex;
		flex-direction: column;
	}
	.weight-date {
		font-size: 14.5px;
		font-weight: 600;
		color: var(--color-text-primary);
	}
	/* The same secondary line as the Babies list's "Born {date} · {age}". */
	.weight-age {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin-top: 2px;
	}
	/* Sage for a gain, peach for a loss — peach rather than danger red, since a lighter reading is
	   worth noticing but isn't in itself an error state. */
	.weight-delta {
		font-size: 13.5px;
		font-weight: 700;
		color: var(--color-sage);
		min-width: 64px;
		text-align: right;
	}
	.weight-delta.loss {
		color: var(--color-peach);
	}
	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
