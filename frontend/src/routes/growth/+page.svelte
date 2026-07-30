<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import BackButton from '$lib/components/BackButton.svelte';
	import Button from '$lib/components/Button.svelte';
	import WeightChart from '$lib/components/WeightChart.svelte';
	import GrowthIcon from '$lib/components/icons/GrowthIcon.svelte';
	import { requireOnboardedBaby } from '$lib/guard';
	import type { HouseholdBaby } from '$lib/households';
	import { listWeights, type Weight } from '$lib/weights';
	import { formatBirthDate } from '$lib/format';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'error';

	let status: Status = $state('loading');
	let baby: HouseholdBaby | null = $state(null);
	// Oldest first, as returned by the backend — exactly the order the chart wants (left-to-right
	// oldest-to-newest).
	let weights: Weight[] = $state([]);
	let errorMessage = $state('');

	$effect(() => {
		requireOnboardedBaby()
			.then(async (result) => {
				if (!result) return;
				baby = result;
				weights = await listWeights(result.id);
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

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

			{#if weights.length === 0}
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
</style>
