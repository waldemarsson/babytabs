<script lang="ts">
	import { resolve } from '$app/paths';
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		active: 'weight' | 'breastfeeding' | 'sleep';
	}

	let { active }: Props = $props();
</script>

<nav class="tabs" aria-label={t().charts.tabs.label}>
	<a href={resolve('/charts/weight')} aria-current={active === 'weight' ? 'page' : undefined}>
		{t().charts.tabs.weight}
	</a>
	<a
		href={resolve('/charts/breastfeeding')}
		aria-current={active === 'breastfeeding' ? 'page' : undefined}
	>
		{t().charts.tabs.breastfeeding}
	</a>
	<a href={resolve('/charts/sleep')} aria-current={active === 'sleep' ? 'page' : undefined}>
		{t().charts.tabs.sleep}
	</a>
</nav>

<style>
	.tabs {
		display: grid;
		grid-template-columns: repeat(3, minmax(0, 1fr));
		gap: 4px;
		padding: 4px;
		background: var(--color-surface);
		border-radius: var(--radius-pill);
	}

	a {
		min-width: 0;
		padding: 8px 10px;
		border-radius: var(--radius-pill);
		color: var(--color-text-secondary);
		font-size: 13px;
		font-weight: 600;
		text-align: center;
		text-decoration: none;
		white-space: nowrap;
	}

	a[aria-current='page'] {
		background: var(--color-sage);
		color: var(--color-sage-text-on);
	}
</style>
