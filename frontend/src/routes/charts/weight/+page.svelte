<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import BackButton from '$lib/components/BackButton.svelte';
	import Button from '$lib/components/Button.svelte';
	import ChartsTabs from '$lib/components/ChartsTabs.svelte';
	import WeightChart from '$lib/components/WeightChart.svelte';
	import GrowthIcon from '$lib/components/icons/GrowthIcon.svelte';
	import { formatBirthDate } from '$lib/format';
	import { requireOnboardedBaby } from '$lib/guard';
	import type { HouseholdBaby } from '$lib/households';
	import { t } from '$lib/i18n/state.svelte';
	import { listWeights, type Weight } from '$lib/weights';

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

	const weightsNewestFirst = $derived(
		[...weights].sort((a, b) =>
			a.measuredOn === b.measuredOn ? 0 : a.measuredOn < b.measuredOn ? 1 : -1
		)
	);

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
		// eslint-disable-next-line svelte/no-navigation-without-resolve
		goto(resolve('/charts/weight/[weightId]', { weightId: weight.id }) + '?' + query.toString());
	}
</script>

{#if status === 'ready' && baby}
	<div class="screen">
		<div class="content">
			<BackButton onclick={goBack} />
			<h1>{t().charts.title}</h1>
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

			{#if weightsNewestFirst.length > 0}
				<div class="weight-list">
					{#each weightsNewestFirst as weight (weight.id)}
						<button class="weight-row" onclick={() => goEdit(weight)}>
							<span class="weight-date">{formatBirthDate(weight.measuredOn)}</span>
							<span class="weight-grams">{t().charts.weightGrams(weight.grams)}</span>
						</button>
					{/each}
				</div>
			{/if}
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
	.weight-date {
		font-size: 14.5px;
		font-weight: 600;
		color: var(--color-text-primary);
		flex: 1;
	}
	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
