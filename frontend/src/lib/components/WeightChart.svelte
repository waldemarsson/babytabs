<script lang="ts">
	import { getLocaleTag, t } from '#lib/i18n/state.svelte.js';
	import { buildChartScale } from '#lib/weight-chart.js';
	import type { Weight } from '#lib/weights.js';

	interface Props {
		weights: Weight[];
	}

	let { weights }: Props = $props();

	// Fixed card geometry; the axis math itself only ever sees the plot area (inside the margins
	// reserved here for the y-axis gram labels and the x-axis date labels) via `buildChartScale`.
	const VIEW_WIDTH = 340;
	const VIEW_HEIGHT = 200;
	const MARGIN_LEFT = 46;
	const MARGIN_RIGHT = 10;
	const MARGIN_TOP = 12;
	const MARGIN_BOTTOM = 24;
	const PLOT_WIDTH = VIEW_WIDTH - MARGIN_LEFT - MARGIN_RIGHT;
	const PLOT_HEIGHT = VIEW_HEIGHT - MARGIN_TOP - MARGIN_BOTTOM;

	// `getLocaleTag()` is read inside the $derived, not hoisted into a const, so switching language
	// rebuilds the axis labels rather than leaving the previous locale's dates on screen.
	const scale = $derived(buildChartScale(weights, PLOT_WIDTH, PLOT_HEIGHT, getLocaleTag()));

	// A single point has nothing to connect — a lone dot, no polyline (AC18).
	const polylinePoints = $derived(
		scale.points.length > 1
			? scale.points.map((point) => `${point.x + MARGIN_LEFT},${point.y + MARGIN_TOP}`).join(' ')
			: ''
	);

	function formatGramsTick(value: number): string {
		return value.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
	}
</script>

{#if scale.points.length > 0}
	<svg
		class="chart"
		viewBox={`0 0 ${VIEW_WIDTH} ${VIEW_HEIGHT}`}
		role="img"
		aria-label={t().charts.weightChartAriaLabel}
	>
		{#each scale.yTicks as tick (tick.value)}
			<line
				x1={MARGIN_LEFT}
				x2={MARGIN_LEFT + PLOT_WIDTH}
				y1={tick.y + MARGIN_TOP}
				y2={tick.y + MARGIN_TOP}
				class="gridline"
			/>
			<text x={MARGIN_LEFT - 6} y={tick.y + MARGIN_TOP} class="y-label">
				{formatGramsTick(tick.value)}
			</text>
		{/each}

		{#each scale.xTicks as tick (tick.label + tick.x)}
			<text x={tick.x + MARGIN_LEFT} y={VIEW_HEIGHT - 6} class="x-label">
				{tick.label}
			</text>
		{/each}

		{#if polylinePoints}
			<polyline points={polylinePoints} class="line" />
		{/if}

		{#each scale.points as point (point.id)}
			<circle cx={point.x + MARGIN_LEFT} cy={point.y + MARGIN_TOP} r="3.5" class="dot" />
		{/each}
	</svg>
{/if}

<style>
	.chart {
		width: 100%;
		height: auto;
		display: block;
	}

	.gridline {
		stroke: rgba(255, 255, 255, 0.08);
		stroke-width: 1;
	}

	.y-label {
		font-size: 9.5px;
		fill: var(--color-text-tertiary);
		text-anchor: end;
		dominant-baseline: middle;
	}

	.x-label {
		font-size: 9.5px;
		fill: var(--color-text-tertiary);
		text-anchor: middle;
	}

	.line {
		fill: none;
		stroke: var(--color-sage);
		stroke-width: 2;
		stroke-linecap: round;
		stroke-linejoin: round;
	}

	.dot {
		fill: var(--color-sage);
	}
</style>
