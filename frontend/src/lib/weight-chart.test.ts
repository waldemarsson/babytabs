import { describe, expect, it } from 'vitest';
import { buildChartScale } from '#lib/weight-chart.js';
import type { Weight } from '#lib/weights.js';

const WIDTH = 300;
const HEIGHT = 200;

// The backend's validation range for a weight. AC19 says the y-domain is data-driven, so the
// domain must never widen out to this — a 3.9-4.2 kg history plotted on a 200-30000 g axis is a
// flat line.
const VALIDATION_MIN = 200;
const VALIDATION_MAX = 30_000;

function weight(measuredOn: string, grams: number, id = measuredOn): Weight {
	return { id, measuredOn, grams, notes: null, loggedByName: null };
}

describe('buildChartScale', () => {
	it('returns no points for an empty history, so the caller can render the empty state', () => {
		const scale = buildChartScale([], WIDTH, HEIGHT);

		expect(scale.points).toEqual([]);
		expect(scale.yTicks).toEqual([]);
		expect(scale.xTicks).toEqual([]);
	});

	describe('y-domain', () => {
		it('brackets the data without anchoring at zero', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 3800), weight('2026-07-15', 4600)],
				WIDTH,
				HEIGHT
			);

			expect(scale.yMin).toBeGreaterThan(0);
			expect(scale.yMin).toBeLessThanOrEqual(3800);
			expect(scale.yMax).toBeGreaterThanOrEqual(4600);
		});

		it('stays far inside the 200-30000 g validation range', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 3800), weight('2026-07-15', 4600)],
				WIDTH,
				HEIGHT
			);

			expect(scale.yMin).toBeGreaterThan(VALIDATION_MIN);
			expect(scale.yMax).toBeLessThan(VALIDATION_MAX);
		});

		it('synthesizes a window around a single reading', () => {
			const scale = buildChartScale([weight('2026-07-01', 4000)], WIDTH, HEIGHT);

			expect(scale.yMin).toBeGreaterThan(0);
			expect(scale.yMin).toBeLessThan(4000);
			expect(scale.yMax).toBeGreaterThan(4000);
		});

		it('synthesizes the same window for several identical readings', () => {
			const single = buildChartScale([weight('2026-07-01', 4000)], WIDTH, HEIGHT);
			const repeated = buildChartScale(
				[weight('2026-07-01', 4000), weight('2026-07-08', 4000), weight('2026-07-15', 4000)],
				WIDTH,
				HEIGHT
			);

			expect(repeated.yMin).toBe(single.yMin);
			expect(repeated.yMax).toBe(single.yMax);
		});

		it('applies the 200 g minimum span so a near-flat trend does not read as a climb', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 4000), weight('2026-07-15', 4010)],
				WIDTH,
				HEIGHT
			);

			expect(scale.yMax - scale.yMin).toBeGreaterThanOrEqual(200);
		});

		it('always spans at least one tick step', () => {
			const scale = buildChartScale([weight('2026-07-01', 4000)], WIDTH, HEIGHT);

			expect(scale.yMax).toBeGreaterThan(scale.yMin);
			expect(scale.yTicks.length).toBeGreaterThan(1);
		});
	});

	describe('point placement', () => {
		it('maps the heaviest reading nearest the top, since SVG y grows downward', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 3800), weight('2026-07-15', 4600)],
				WIDTH,
				HEIGHT
			);
			const [first, second] = scale.points;

			expect(second!.y).toBeLessThan(first!.y);
		});

		it('spreads points left-to-right across the width by date', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 3800), weight('2026-07-08', 4100), weight('2026-07-15', 4600)],
				WIDTH,
				HEIGHT
			);

			// Held off both edges by X_INSET_FRACTION (6% of 300 = 18px), so the outermost readings
			// and their date labels sit inside the plot rather than on its boundary.
			expect(scale.points.map((point) => point.x)).toEqual([18, WIDTH / 2, WIDTH - 18]);
		});

		it('insets the first and last point rather than pinning them to the plot edges', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 3800), weight('2026-07-15', 4600)],
				WIDTH,
				HEIGHT
			);
			const [first, last] = scale.points;

			expect(first!.x).toBeGreaterThan(0);
			expect(last!.x).toBeLessThan(WIDTH);
			expect(first!.x).toBeCloseTo(WIDTH - last!.x);
		});

		it('centers every point horizontally when the whole history is one date', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 4000, 'a'), weight('2026-07-01', 4200, 'b')],
				WIDTH,
				HEIGHT
			);

			expect(scale.points.map((point) => point.x)).toEqual([WIDTH / 2, WIDTH / 2]);
		});

		it('carries the source data through so the caller need not re-derive it', () => {
			const scale = buildChartScale([weight('2026-07-01', 4000, 'w1')], WIDTH, HEIGHT);

			expect(scale.points[0]).toMatchObject({
				id: 'w1',
				grams: 4000,
				measuredOn: '2026-07-01'
			});
		});
	});

	describe('x-axis ticks', () => {
		it('labels every date of a short history', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 3800), weight('2026-07-15', 4600)],
				WIDTH,
				HEIGHT
			);

			expect(scale.xTicks.map((tick) => tick.label)).toEqual(['Jul 1', 'Jul 15']);
		});

		it('collapses repeated dates to one label', () => {
			const scale = buildChartScale(
				[weight('2026-07-01', 4000, 'a'), weight('2026-07-01', 4200, 'b')],
				WIDTH,
				HEIGHT
			);

			expect(scale.xTicks).toHaveLength(1);
		});

		it('thins a long history to at most six labels, keeping the first and last', () => {
			const weights = [
				weight('2026-07-01', 3800),
				weight('2026-07-03', 3850),
				weight('2026-07-05', 3900),
				weight('2026-07-07', 3950),
				weight('2026-07-09', 4000),
				weight('2026-07-11', 4050),
				weight('2026-07-13', 4100),
				weight('2026-07-15', 4150),
				weight('2026-07-17', 4200),
				weight('2026-07-19', 4250)
			];

			const labels = buildChartScale(weights, WIDTH, HEIGHT).xTicks.map((tick) => tick.label);

			expect(labels.length).toBeLessThanOrEqual(6);
			expect(labels[0]).toBe('Jul 1');
			expect(labels[labels.length - 1]).toBe('Jul 19');
		});
	});
});
