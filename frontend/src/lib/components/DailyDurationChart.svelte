<script lang="ts">
	import { buildDailyDurationChart } from '#lib/daily-duration-chart.js';
	import type { DailyDurationDay, DailyDurationYAxis } from '#lib/daily-duration-chart.js';
	import { getLocaleTag } from '#lib/i18n/state.svelte.js';

	// The copy is the caller's: this chart is shared by the breastfeeding and sleep tabs, so the
	// accessible name and both label formatters come in as props. Pass them as `t()` reads/calls at
	// the use site so a language switch re-renders them (see 06-i18n.md).
	interface Props {
		days: DailyDurationDay[];
		/** The chart's `role="img"` accessible name. */
		ariaLabel: string;
		/** A bar's accessible name and visible detail, from its short date label and its total. */
		formatBarDetail: (dateLabel: string, totalMinutes: number) => string;
		/** A y-axis gridline label, from its value in minutes. */
		formatYTick: (minutes: number) => string;
		/** The y-axis step rule — see `DailyDurationYAxis`. */
		yAxis?: DailyDurationYAxis;
	}

	let { days, ariaLabel, formatBarDetail, formatYTick, yAxis = 'minutes' }: Props = $props();

	// Fixed card geometry, matching WeightChart's precedent; the bar math itself only ever sees the
	// plot area (inside the margins reserved here for the y-axis duration labels and the x-axis date
	// labels) via `buildDailyDurationChart`.
	const VIEW_WIDTH = 340;
	const VIEW_HEIGHT = 200;
	const MARGIN_LEFT = 60;
	const MARGIN_RIGHT = 10;
	const MARGIN_TOP = 12;
	const MARGIN_BOTTOM = 24;
	const PLOT_WIDTH = VIEW_WIDTH - MARGIN_LEFT - MARGIN_RIGHT;
	const PLOT_HEIGHT = VIEW_HEIGHT - MARGIN_TOP - MARGIN_BOTTOM;

	// Locale read inside the $derived so a language switch rebuilds the bar/axis date labels; see
	// `WeightChart.svelte`.
	const scale = $derived(
		buildDailyDurationChart(days, PLOT_WIDTH, PLOT_HEIGHT, getLocaleTag(), yAxis)
	);

	// Which bar's detail is currently shown to a sighted user (pointer hover or keyboard focus).
	// Every bar always carries its own aria-label regardless of this state, for screen readers.
	let activeIndex: number | null = $state(null);

	function detailFor(index: number): string {
		const bar = scale.bars[index];
		if (!bar) return '';
		return formatBarDetail(bar.label, bar.totalMinutes);
	}

	function activate(index: number): void {
		activeIndex = index;
	}

	function deactivate(index: number): void {
		if (activeIndex === index) activeIndex = null;
	}
</script>

{#if scale.bars.length > 0}
	<div class="chart-wrapper">
		<svg
			class="chart"
			viewBox={`0 0 ${VIEW_WIDTH} ${VIEW_HEIGHT}`}
			role="img"
			aria-label={ariaLabel}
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
					{formatYTick(tick.value)}
				</text>
			{/each}

			{#each scale.xTicks as tick (tick.label + tick.x)}
				<text x={tick.x + MARGIN_LEFT} y={VIEW_HEIGHT - 6} class="x-label">
					{tick.label}
				</text>
			{/each}

			<g role="table">
				<g role="row">
					{#each scale.bars as bar, index (bar.date)}
						<!-- The visible bar can be zero-height (a day with nothing recorded),
						     which leaves it with no hit area of its own — the invisible
						     full-height rect below is the actual pointer/keyboard target for
						     every bar, including zero-height ones. -->
						<rect
							x={bar.x + MARGIN_LEFT}
							y={bar.y + MARGIN_TOP}
							width={bar.width}
							height={bar.height}
							class="bar"
							aria-hidden="true"
						/>
						<!-- `role="cell"` (not `button`): the target only reveals a detail
						     string on hover/focus (see `detailFor`/`activeIndex` below) rather
						     than performing an action, so `role="button"` would misrepresent it
						     as actionable to assistive tech. Nesting it in `role="row"` inside
						     `role="table"` above gives every bar correct, non-actionable
						     "one read-only table cell per day" semantics, while `tabindex="0"`
						     + `aria-label` keep it individually keyboard-focusable and
						     screen-reader-nameable. -->
						<rect
							x={bar.x + MARGIN_LEFT}
							y={MARGIN_TOP}
							width={bar.width}
							height={PLOT_HEIGHT}
							class="hit"
							tabindex="0"
							role="cell"
							aria-label={detailFor(index)}
							onpointerenter={() => activate(index)}
							onpointerleave={() => deactivate(index)}
							onfocus={() => activate(index)}
							onblur={() => deactivate(index)}
						/>
					{/each}
				</g>
			</g>
		</svg>

		<p class="detail" aria-live="polite">
			{activeIndex !== null ? detailFor(activeIndex) : ''}
		</p>
	</div>
{/if}

<style>
	.chart-wrapper {
		display: flex;
		flex-direction: column;
		gap: 4px;
	}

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

	.bar {
		fill: var(--color-sage);
	}

	.hit {
		fill: transparent;
		cursor: pointer;
	}

	.hit:focus-visible {
		outline: 2px solid var(--color-sage);
		outline-offset: -2px;
	}

	.detail {
		min-height: 14px;
		margin: 0;
		font-size: 12px;
		color: var(--color-text-secondary);
		text-align: center;
	}
</style>
