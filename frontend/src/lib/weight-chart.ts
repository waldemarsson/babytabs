// Pure scale/axis math for the growth chart — no Svelte, no DOM. `WeightChart.svelte` renders
// what this module computes; this is the single place AC19/AC20's y-axis rules live, so they can
// be reasoned about (and, per the T5 gate, verified by inspection) independently of any markup.

import type { Weight } from '#lib/weights.js';

/** One plotted point: pixel position plus the source data, so the caller can render a tooltip or
 *  label without re-deriving it. */
export interface ChartPoint {
	id: string;
	x: number;
	y: number;
	grams: number;
	measuredOn: string;
}

/** The full set of pixel-space data the chart component needs to draw the plot, the y-axis
 *  gridlines/labels, and the (possibly thinned) x-axis date labels. */
export interface ChartScale {
	points: ChartPoint[];
	yTicks: { value: number; y: number }[];
	xTicks: { label: string; x: number }[];
	yMin: number;
	yMax: number;
}

/** Minimum axis span, in grams (~200 g) — a near-flat trend (two readings a few grams apart)
 *  still gets a legible amount of vertical room instead of reading as a dramatic climb (AC20). */
const MIN_SPAN_GRAMS = 200;

/** Fraction of the (already floor-enforced) span added as breathing room on each side of the
 *  data before rounding out to a nice tick step. */
const PADDING_FRACTION = 0.2;

/** Fraction of the single weight used (when it's the larger of the two options) to synthesize a
 *  y-domain when there is only one data point and no span to compute one from (AC18/AC20). */
const SINGLE_POINT_FRACTION = 0.05;

/** Hard cap on x-axis labels so a long history thins out rather than overlapping. */
const MAX_X_TICKS = 6;

/** Fraction of the plot width held back at each end, so the first and last readings sit inside the
 *  plot instead of on its edges. Also keeps their date labels — which are centred on the point —
 *  from overhanging the card, since the component's right margin alone is narrower than half a
 *  label. */
const X_INSET_FRACTION = 0.06;

/** Builds the pure scale/axis data for the growth chart: point positions within a `width`×`height`
 *  pixel box, a data-driven y-domain that is never zero-anchored and never the 200–30000 g
 *  validation range (AC19), and a thinned set of x-axis date ticks (AC14, edge cases). Returns an
 *  empty `points` array for zero weights so the caller can render the empty state instead of an
 *  empty chart (AC17).
 *
 *  `localeTag` is a BCP-47 tag for the axis date labels, passed in rather than read from
 *  `getLocaleTag()` here: this module stays free of any `#lib/i18n` import so it remains
 *  framework-free and testable on its own, and a caller can render a chart in a chosen locale
 *  without touching global state. `WeightChart.svelte` supplies the active one.
 */
export function buildChartScale(
	weights: Weight[],
	width: number,
	height: number,
	localeTag: string
): ChartScale {
	if (weights.length === 0) {
		return { points: [], yTicks: [], xTicks: [], yMin: 0, yMax: 0 };
	}

	const gramsValues = weights.map((weight) => weight.grams);
	const dataMin = Math.min(...gramsValues);
	const dataMax = Math.max(...gramsValues);
	const { yMin, yMax } = computeYDomain(dataMin, dataMax);
	const ySpan = yMax - yMin;

	const times = weights.map((weight) => dateToUtcMs(weight.measuredOn));
	const timeMin = Math.min(...times);
	const timeMax = Math.max(...times);

	const points: ChartPoint[] = weights.map((weight, index) => ({
		id: weight.id,
		x: mapX(times[index] ?? timeMin, timeMin, timeMax, width),
		y: mapY(weight.grams, yMin, ySpan, height),
		grams: weight.grams,
		measuredOn: weight.measuredOn
	}));

	const step = niceStep(ySpan, 4);
	const yTicks: { value: number; y: number }[] = [];
	for (let value = yMin; value <= yMax + step / 1000; value += step) {
		yTicks.push({ value, y: mapY(value, yMin, ySpan, height) });
	}

	// One formatter for the whole build, not one per tick — same reasoning as the breastfeeding
	// chart's, and it can no longer be hoisted to module scope now that the locale is a parameter.
	const dateFormatter = new Intl.DateTimeFormat(localeTag, {
		month: 'short',
		day: 'numeric',
		timeZone: 'UTC'
	});
	const xTicks = buildXTicks(weights, times, timeMin, timeMax, width, dateFormatter);

	return { points, yTicks, xTicks, yMin, yMax };
}

/** The y-domain rule at the heart of AC19/AC20: `[min, max]` padded outward to round tick values,
 *  with a floor on the total span so near-identical readings don't render as a dramatic climb, and
 *  a synthesized window (not a computed one) when there's only one reading to plot. Never
 *  zero-anchored — the domain always brackets the data, however tightly. */
function computeYDomain(dataMin: number, dataMax: number): { yMin: number; yMax: number } {
	const rawSpan = dataMax - dataMin;
	const center = (dataMin + dataMax) / 2;

	let domainMin: number;
	let domainMax: number;
	if (rawSpan === 0) {
		// A single weight (or several identical readings) carries no span to compute — synthesize
		// one: the larger of ±5% of the weight or a ±100 g half-window.
		const halfSpan = Math.max(dataMin * SINGLE_POINT_FRACTION, MIN_SPAN_GRAMS / 2);
		domainMin = center - halfSpan;
		domainMax = center + halfSpan;
	} else {
		const flooredSpan = Math.max(rawSpan, MIN_SPAN_GRAMS);
		const paddedHalfSpan = (flooredSpan / 2) * (1 + PADDING_FRACTION);
		domainMin = center - paddedHalfSpan;
		domainMax = center + paddedHalfSpan;
	}

	const step = niceStep(domainMax - domainMin, 4);
	const yMin = Math.floor(domainMin / step) * step;
	let yMax = Math.ceil(domainMax / step) * step;
	if (yMax <= yMin) {
		yMax = yMin + step;
	}

	return { yMin, yMax };
}

/** Picks a "nice" (1/2/5 × a power of ten) tick step for a numeric range, aiming for roughly
 *  `targetTicks` gridlines — the standard chart-axis rounding rule, applied here to grams rather
 *  than a generic linear scale. */
function niceStep(range: number, targetTicks: number): number {
	const roughStep = range / Math.max(targetTicks, 1);
	if (!(roughStep > 0)) {
		return MIN_SPAN_GRAMS;
	}

	const magnitude = Math.pow(10, Math.floor(Math.log10(roughStep)));
	const normalized = roughStep / magnitude;
	const niceNormalized = normalized <= 1 ? 1 : normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10;
	return niceNormalized * magnitude;
}

function dateToUtcMs(measuredOn: string): number {
	return new Date(`${measuredOn}T00:00:00Z`).getTime();
}

/** Maps a UTC timestamp onto `[inset, width - inset]` — the plot spans the full `width`, but the
 *  data is held off both edges by `X_INSET_FRACTION`. When every point falls on the same date
 *  (`timeMax === timeMin`), returns the horizontal center rather than dividing by zero (edge case:
 *  all weights on one date). */
function mapX(time: number, timeMin: number, timeMax: number, width: number): number {
	if (timeMax === timeMin) {
		return width / 2;
	}
	const inset = width * X_INSET_FRACTION;
	return inset + ((time - timeMin) / (timeMax - timeMin)) * (width - 2 * inset);
}

/** Maps a gram value onto `[0, height]`, with 0 (top) at `yMax` and `height` (bottom) at `yMin` —
 *  SVG y grows downward, so the largest value gets the smallest pixel y. */
function mapY(grams: number, yMin: number, ySpan: number, height: number): number {
	if (ySpan <= 0) {
		return height / 2;
	}
	return height - ((grams - yMin) / ySpan) * height;
}

/** Formats a `YYYY-MM-DD` date as a short axis label — "Jul 1" under `en-US`, "1 juli" under
 *  `sv-SE`. Takes the formatter rather than a locale tag so the caller owns the allocation.
 *  Parsed and formatted at UTC on purpose, whatever the locale: the date string is already a
 *  Stockholm calendar day, and re-interpreting it in the device's zone would shift the label by a
 *  day for a device west of Stockholm. */
function formatAxisDate(measuredOn: string, formatter: Intl.DateTimeFormat): string {
	return formatter.format(new Date(`${measuredOn}T00:00:00Z`));
}

/** Builds the x-axis date ticks, thinned to at most `MAX_X_TICKS` — one per unique date when the
 *  history is short, otherwise an evenly-spaced sample (always including the first and last
 *  date) so labels never overlap on a long history. */
function buildXTicks(
	weights: Weight[],
	times: number[],
	timeMin: number,
	timeMax: number,
	width: number,
	dateFormatter: Intl.DateTimeFormat
): { label: string; x: number }[] {
	const seen = new Set<string>();
	const uniqueDates: { measuredOn: string; x: number }[] = [];
	weights.forEach((weight, index) => {
		if (seen.has(weight.measuredOn)) {
			return;
		}
		seen.add(weight.measuredOn);
		uniqueDates.push({
			measuredOn: weight.measuredOn,
			x: mapX(times[index] ?? timeMin, timeMin, timeMax, width)
		});
	});

	if (uniqueDates.length <= MAX_X_TICKS) {
		return uniqueDates.map((entry) => ({
			label: formatAxisDate(entry.measuredOn, dateFormatter),
			x: entry.x
		}));
	}

	const lastIndex = uniqueDates.length - 1;
	const indexStep = lastIndex / (MAX_X_TICKS - 1);
	const usedIndices = new Set<number>();
	const ticks: { label: string; x: number }[] = [];
	for (let i = 0; i < MAX_X_TICKS; i++) {
		const idx = Math.round(i * indexStep);
		if (usedIndices.has(idx)) {
			continue;
		}
		usedIndices.add(idx);
		const candidate = uniqueDates[idx];
		if (!candidate) {
			continue;
		}
		ticks.push({ label: formatAxisDate(candidate.measuredOn, dateFormatter), x: candidate.x });
	}
	return ticks;
}
