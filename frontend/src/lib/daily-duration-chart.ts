// Pure bar-geometry math for the Charts daily-duration bar charts (breastfeeding and sleep) — no
// Svelte, no DOM, matching `weight-chart.ts`'s precedent for this codebase (see 05-code-quality.md:
// logic worth testing on its own is extracted to a framework-free `#lib/*.js` module).
// `DailyDurationChart.svelte` renders what this module computes.
//
// `DailyDurationDay` is declared here once; `#lib/breastfeeding.js` and `#lib/sleep.js` alias it as
// `BreastfeedingDay`/`SleepDay` rather than redeclaring it, so both history endpoints share one
// definition of the shape they return.

/** One Stockholm calendar day's total, as the backend's history endpoints return it. */
export interface DailyDurationDay {
	date: string;
	totalMinutes: number;
}

/** How the y-axis picks its gridline step. `minutes` rounds to 1/2/5 × a power of ten minutes
 *  (breastfeeding: "20 min", "40 min"); `hours` rounds to whole-hour steps (half an hour for a
 *  range of only short naps) so labels read "4h", "8h" rather than "240 min" (sleep). */
export type DailyDurationYAxis = 'minutes' | 'hours';

/** One plotted bar: pixel geometry plus the source data and a pre-formatted short date label, so
 *  the caller can build an accessible name/tooltip without re-deriving the date format. */
export interface DailyDurationBar {
	date: string;
	totalMinutes: number;
	/** Short, locale-independent date label ("Jul 1") — see `formatShortDate`. */
	label: string;
	x: number;
	y: number;
	width: number;
	height: number;
}

/** The full set of pixel-space data the chart component needs: the bars, the zero-anchored y-axis
 *  gridlines/labels, and the (possibly thinned) x-axis date ticks. */
export interface DailyDurationChartScale {
	bars: DailyDurationBar[];
	yTicks: { value: number; y: number }[];
	xTicks: { label: string; x: number }[];
	yMax: number;
}

/** Floor for the y-axis top when every day in range is zero, so an empty-looking range still
 *  renders a legible axis instead of a degenerate 0–0 domain. */
const MIN_Y_MAX_MINUTES = 30;

/** Headroom added above the tallest bar so it doesn't touch the top edge of the plot. */
const PADDING_FRACTION = 0.15;

/** Hard cap on x-axis labels so 90 daily bars thin out rather than overlapping. */
const MAX_X_TICKS = 6;

/** Fraction of each day's horizontal slot left as a gap between bars. */
const BAR_GAP_FRACTION = 0.3;

/** Candidate `hours` y-axis steps, in minutes, smallest first — the first one at least as large as
 *  the rough step wins. Past the last, the step grows in whole multiples of it. */
const HOUR_STEPS_MINUTES = [30, 60, 120, 180, 240, 360, 480, 720];

/** Builds the pure bar geometry/axis data for a daily-duration history chart: a zero-anchored
 *  (never data-cropped) y-domain with a "nice" rounded top and matching gridlines, one evenly
 *  spaced bar per day (zero-height for a day with nothing recorded), and a thinned set of x-axis
 *  date ticks that always keeps the first and last day labeled. Returns empty geometry for an empty
 *  `days` array so the caller can render its own empty state.
 *
 *  `localeTag` is a BCP-47 tag for the bar/axis date labels, passed in rather than read from
 *  `getLocaleTag()` here so this module keeps no `#lib/i18n` import — see `weight-chart.ts`.
 *  `yAxis` picks the gridline step rule (see `DailyDurationYAxis`); only the step changes, never
 *  the bar geometry.
 */
export function buildDailyDurationChart(
	days: DailyDurationDay[],
	width: number,
	height: number,
	localeTag: string,
	yAxis: DailyDurationYAxis = 'minutes'
): DailyDurationChartScale {
	if (days.length === 0) {
		return { bars: [], yTicks: [], xTicks: [], yMax: 0 };
	}

	// Allocated once per build rather than once per bar: a 90-day range is 90 labels, and building
	// a `DateTimeFormat` is the expensive part. It used to be a module-scope constant, which is no
	// longer possible now that the locale varies.
	const dateFormatter = new Intl.DateTimeFormat(localeTag, {
		month: 'short',
		day: 'numeric',
		timeZone: 'UTC'
	});

	const maxTotal = Math.max(...days.map((day) => day.totalMinutes));
	const { yMax, step } = computeYAxis(maxTotal, yAxis);

	const slotWidth = width / days.length;
	const barWidth = slotWidth * (1 - BAR_GAP_FRACTION);
	const barGap = slotWidth - barWidth;

	const bars: DailyDurationBar[] = days.map((day, index) => {
		const barHeight = yMax > 0 ? Math.min((day.totalMinutes / yMax) * height, height) : 0;
		return {
			date: day.date,
			totalMinutes: day.totalMinutes,
			label: formatShortDate(day.date, dateFormatter),
			x: index * slotWidth + barGap / 2,
			y: height - barHeight,
			width: barWidth,
			height: barHeight
		};
	});

	const yTicks: { value: number; y: number }[] = [];
	for (let value = 0; value <= yMax + step / 1000; value += step) {
		yTicks.push({ value, y: height - (value / yMax) * height });
	}

	return { bars, yTicks, xTicks: buildXTicks(bars), yMax };
}

/** The zero-anchored y-domain rule: `[0, yMax]`, where `yMax` is the tallest total padded outward
 *  to a round tick value (never cropped to the data, unlike the weight chart's data-bracketing
 *  domain), with a floor so an all-zero range still renders a legible axis. Also returns the tick
 *  step so the caller doesn't re-derive it for `yTicks`. */
function computeYAxis(maxTotal: number, yAxis: DailyDurationYAxis): { yMax: number; step: number } {
	const target = maxTotal <= 0 ? MIN_Y_MAX_MINUTES : maxTotal * (1 + PADDING_FRACTION);
	const step = yAxis === 'hours' ? niceHourStep(target, 4) : niceStep(target, 4);
	const yMax = Math.ceil(target / step) * step;
	return { yMax, step };
}

/** Picks a "nice" (1/2/5 × a power of ten) tick step for a numeric range, aiming for roughly
 *  `targetTicks` gridlines — the standard chart-axis rounding rule (see `weight-chart.ts`'s
 *  identically named helper; kept local here so this module stays independently testable). */
function niceStep(range: number, targetTicks: number): number {
	const roughStep = range / Math.max(targetTicks, 1);
	if (!(roughStep > 0)) {
		return MIN_Y_MAX_MINUTES;
	}

	const magnitude = Math.pow(10, Math.floor(Math.log10(roughStep)));
	const normalized = roughStep / magnitude;
	const niceNormalized = normalized <= 1 ? 1 : normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10;
	return niceNormalized * magnitude;
}

/** Picks a whole-hour tick step (in minutes) for a range, aiming for roughly `targetTicks`
 *  gridlines: the smallest of `HOUR_STEPS_MINUTES` that covers the rough step, so a 20-hour day
 *  gets 6-hour gridlines and a 3-hour day hourly ones. Half an hour is the floor, so a range with
 *  only short naps still gets more than one gridline. */
function niceHourStep(range: number, targetTicks: number): number {
	const roughStep = range / Math.max(targetTicks, 1);
	const largest = HOUR_STEPS_MINUTES[HOUR_STEPS_MINUTES.length - 1] ?? 720;
	return (
		HOUR_STEPS_MINUTES.find((candidate) => candidate >= roughStep) ??
		Math.ceil(roughStep / largest) * largest
	);
}

/** Formats a `YYYY-MM-DD` date as a short label — "Jul 1" under `en-US`, "1 juli" under `sv-SE`.
 *  Takes the caller's formatter, which is built once per chart (see `buildDailyDurationChart`).
 *
 *  Parsed and formatted at UTC on purpose, in every locale (see `weight-chart.ts`'s
 *  `formatAxisDate`) so the label reads the same regardless of the viewing device's timezone — the
 *  date string is a Stockholm calendar day already; re-interpreting it in the device's local zone
 *  (e.g. via a bare `new Date(date)`, which most engines parse as UTC midnight then would format
 *  back out in local time) risks rendering the wrong day for a device west of Stockholm. */
function formatShortDate(date: string, formatter: Intl.DateTimeFormat): string {
	return formatter.format(new Date(`${date}T00:00:00Z`));
}

/** Builds the x-axis date ticks — one per bar for up to seven days, otherwise an evenly
 * index-spaced sample of a long range that always includes the first and last bar, so labels remain
 * readable. */
function buildXTicks(bars: DailyDurationBar[]): { label: string; x: number }[] {
	if (bars.length <= 7) {
		return bars.map((bar) => ({ label: bar.label, x: bar.x + bar.width / 2 }));
	}

	const lastIndex = bars.length - 1;
	const indexStep = lastIndex / (MAX_X_TICKS - 1);
	const usedIndices = new Set<number>();
	const ticks: { label: string; x: number }[] = [];
	for (let i = 0; i < MAX_X_TICKS; i++) {
		const idx = Math.round(i * indexStep);
		if (usedIndices.has(idx)) {
			continue;
		}
		usedIndices.add(idx);
		const bar = bars[idx];
		if (!bar) {
			continue;
		}
		ticks.push({ label: bar.label, x: bar.x + bar.width / 2 });
	}
	return ticks;
}
