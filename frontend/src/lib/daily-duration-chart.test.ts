import { describe, expect, it } from 'vitest';
import { buildDailyDurationChart, type DailyDurationDay } from '#lib/daily-duration-chart.js';

const WIDTH = 300;
const HEIGHT = 150;

// The locale tag the date-label assertions below are written against. Passed explicitly at every
// call site rather than defaulted inside the builder, so a chart's dates can never silently fall
// back to English once a second locale exists; `localizes the date labels` covers the other tag.
const EN = 'en-US';
const SV = 'sv-SE';

/** Builds an oldest-first run of `n` days starting at `startDate`, applying `totalMinutes` per
 *  index via `totalsByIndex` (defaulting to zero) — mirrors the shape the history endpoint returns. */
function days(
	startDate: string,
	n: number,
	totalsByIndex: Record<number, number> = {}
): DailyDurationDay[] {
	const start = new Date(`${startDate}T00:00:00Z`);
	return Array.from({ length: n }, (_, i) => {
		const d = new Date(start);
		d.setUTCDate(d.getUTCDate() + i);
		return { date: d.toISOString().slice(0, 10), totalMinutes: totalsByIndex[i] ?? 0 };
	});
}

describe('buildDailyDurationChart', () => {
	it('returns empty geometry for an empty range', () => {
		const scale = buildDailyDurationChart([], WIDTH, HEIGHT, EN);

		expect(scale.bars).toEqual([]);
		expect(scale.yTicks).toEqual([]);
		expect(scale.xTicks).toEqual([]);
		expect(scale.yMax).toBe(0);
	});

	describe('7/30/90-day geometry', () => {
		it.each([7, 30, 90])('renders exactly %i evenly spaced bars', (n) => {
			const scale = buildDailyDurationChart(days('2026-07-01', n, { 0: 20 }), WIDTH, HEIGHT, EN);

			expect(scale.bars).toHaveLength(n);
			// Evenly spaced: each bar's slot is width/n wide, so consecutive bar left edges are a
			// constant width/n apart.
			const slotWidth = WIDTH / n;
			for (let i = 1; i < scale.bars.length; i++) {
				expect(scale.bars[i]!.x - scale.bars[i - 1]!.x).toBeCloseTo(slotWidth);
			}
			// Bars stay within the plot box.
			for (const bar of scale.bars) {
				expect(bar.x).toBeGreaterThanOrEqual(0);
				expect(bar.x + bar.width).toBeLessThanOrEqual(WIDTH + 1e-9);
				expect(bar.height).toBeGreaterThanOrEqual(0);
				expect(bar.height).toBeLessThanOrEqual(HEIGHT);
			}
		});
	});

	describe('all-zero and flat totals', () => {
		it('gives every bar zero height when every day is zero, with a legible non-zero y-axis', () => {
			const scale = buildDailyDurationChart(days('2026-07-01', 30), WIDTH, HEIGHT, EN);

			expect(scale.bars.every((bar) => bar.height === 0)).toBe(true);
			expect(scale.bars.every((bar) => bar.y === HEIGHT)).toBe(true);
			expect(scale.yMax).toBeGreaterThan(0);
		});

		it('keeps a flat (identical, non-zero) total off the very top of the plot', () => {
			const totals: Record<number, number> = {};
			for (let i = 0; i < 7; i++) totals[i] = 20;
			const scale = buildDailyDurationChart(days('2026-07-01', 7, totals), WIDTH, HEIGHT, EN);

			expect(scale.yMax).toBeGreaterThan(20);
			for (const bar of scale.bars) {
				expect(bar.height).toBeLessThan(HEIGHT);
				expect(bar.height).toBeGreaterThan(0);
			}
		});
	});

	describe('y-domain/ticks', () => {
		it('is always zero-anchored, never cropped to the data minimum', () => {
			const scale = buildDailyDurationChart(days('2026-07-01', 7, { 3: 45 }), WIDTH, HEIGHT, EN);

			expect(scale.yTicks[0]!.value).toBe(0);
			expect(scale.yTicks[0]!.y).toBe(HEIGHT);
		});

		it('produces ticks whose y positions decrease as the value increases', () => {
			const scale = buildDailyDurationChart(days('2026-07-01', 7, { 3: 45 }), WIDTH, HEIGHT, EN);

			for (let i = 1; i < scale.yTicks.length; i++) {
				expect(scale.yTicks[i]!.y).toBeLessThan(scale.yTicks[i - 1]!.y);
			}
			expect(scale.yTicks.length).toBeGreaterThan(1);
		});

		it("the tallest bar's height corresponds to its share of yMax", () => {
			const scale = buildDailyDurationChart(days('2026-07-01', 7, { 3: 45 }), WIDTH, HEIGHT, EN);

			const tallest = scale.bars[3]!;
			expect(tallest.height).toBeCloseTo((45 / scale.yMax) * HEIGHT);
		});
	});

	describe('x-axis ticks', () => {
		it('labels every day in a seven-day range in chronological order', () => {
			const scale = buildDailyDurationChart(days('2026-07-27', 7), WIDTH, HEIGHT, EN);

			expect(scale.xTicks).toHaveLength(7);
			expect(scale.xTicks.map((tick) => tick.label)).toEqual([
				'Jul 27',
				'Jul 28',
				'Jul 29',
				'Jul 30',
				'Jul 31',
				'Aug 1',
				'Aug 2'
			]);
		});

		it('thins a 30-day range to at most six labels, keeping the first and last', () => {
			const scale = buildDailyDurationChart(days('2026-07-01', 30), WIDTH, HEIGHT, EN);

			expect(scale.xTicks.length).toBeLessThanOrEqual(6);
			expect(scale.xTicks[0]!.label).toBe('Jul 1');
			expect(scale.xTicks[scale.xTicks.length - 1]!.label).toBe('Jul 30');
		});

		it('thins a 90-day range to at most six labels, keeping the first and last', () => {
			const scale = buildDailyDurationChart(days('2026-05-01', 90), WIDTH, HEIGHT, EN);

			expect(scale.xTicks.length).toBeLessThanOrEqual(6);
			expect(scale.xTicks[0]!.label).toBe('May 1');
			expect(scale.xTicks[scale.xTicks.length - 1]!.label).toBe('Jul 29');
		});

		// Only the words change with the locale; tick count and x positions are geometry.
		it('localizes the date labels without disturbing the geometry', () => {
			const range = days('2026-07-01', 7, { 2: 33 });

			const english = buildDailyDurationChart(range, WIDTH, HEIGHT, EN);
			const swedish = buildDailyDurationChart(range, WIDTH, HEIGHT, SV);

			expect(english.xTicks[0]!.label).toBe('Jul 1');
			expect(swedish.xTicks[0]!.label).toBe('1 juli');
			expect(swedish.bars.map((bar) => bar.label)).toEqual([
				'1 juli',
				'2 juli',
				'3 juli',
				'4 juli',
				'5 juli',
				'6 juli',
				'7 juli'
			]);
			expect(swedish.xTicks.map((tick) => tick.x)).toEqual(english.xTicks.map((tick) => tick.x));
		});
	});

	describe('date-only formatting', () => {
		// The simulated device zone is Pacific/Auckland (see vite.config.ts) — a date label built
		// via the device's local timezone would silently roll a day near midnight. Labels here must
		// read the calendar date literally, independent of that device zone.
		it('formats the bar label from the date string alone, unaffected by the device timezone', () => {
			const scale = buildDailyDurationChart(days('2026-01-01', 7), WIDTH, HEIGHT, EN);

			expect(scale.bars.map((bar) => bar.label)).toEqual([
				'Jan 1',
				'Jan 2',
				'Jan 3',
				'Jan 4',
				'Jan 5',
				'Jan 6',
				'Jan 7'
			]);
		});
	});

	describe("the 'hours' y-axis (sleep)", () => {
		const tickValues = (scale: { yTicks: { value: number }[] }) =>
			scale.yTicks.map((tick) => tick.value);

		it('steps a 20-hour day in 6-hour gridlines up to 24h, so the tallest bar stays legible', () => {
			const scale = buildDailyDurationChart(
				days('2026-07-01', 7, { 2: 20 * 60, 4: 13 * 60 }),
				WIDTH,
				HEIGHT,
				EN,
				'hours'
			);

			expect(tickValues(scale)).toEqual([0, 360, 720, 1080, 1440]);
			expect(scale.yMax).toBe(1440);
			expect(scale.bars[2]!.height).toBeLessThan(HEIGHT);
		});

		it('steps a typical 14-hour day in whole-hour gridlines', () => {
			const scale = buildDailyDurationChart(
				days('2026-07-01', 30, { 5: 14 * 60 + 20 }),
				WIDTH,
				HEIGHT,
				EN,
				'hours'
			);

			const values = tickValues(scale);
			expect(values[0]).toBe(0);
			expect(values.length).toBeGreaterThan(2);
			for (const value of values) expect(value % 60).toBe(0);
			expect(scale.yMax).toBeGreaterThan(14 * 60 + 20);
		});

		it('uses hourly gridlines for a 3-hour day', () => {
			const scale = buildDailyDurationChart(
				days('2026-07-01', 7, { 0: 180 }),
				WIDTH,
				HEIGHT,
				EN,
				'hours'
			);

			expect(tickValues(scale)).toEqual([0, 60, 120, 180, 240]);
		});

		it('falls back to half-hour gridlines when the range holds only short naps', () => {
			const scale = buildDailyDurationChart(
				days('2026-07-01', 7, { 3: 25 }),
				WIDTH,
				HEIGHT,
				EN,
				'hours'
			);

			expect(tickValues(scale)).toEqual([0, 30]);
		});

		it('changes only the y-domain, never the bar slots or date labels', () => {
			const range = days('2026-07-01', 30, { 4: 600, 9: 45 });

			const minutes = buildDailyDurationChart(range, WIDTH, HEIGHT, EN);
			const hours = buildDailyDurationChart(range, WIDTH, HEIGHT, EN, 'hours');

			expect(hours.bars.map((bar) => [bar.x, bar.width, bar.label])).toEqual(
				minutes.bars.map((bar) => [bar.x, bar.width, bar.label])
			);
			expect(hours.xTicks).toEqual(minutes.xTicks);
		});
	});

	it("defaults to the 'minutes' y-axis", () => {
		const range = days('2026-07-01', 7, { 3: 45 });

		expect(buildDailyDurationChart(range, WIDTH, HEIGHT, EN)).toEqual(
			buildDailyDurationChart(range, WIDTH, HEIGHT, EN, 'minutes')
		);
	});

	it('carries the source date and total through each bar so the caller need not re-derive them', () => {
		const scale = buildDailyDurationChart(days('2026-07-01', 7, { 2: 33 }), WIDTH, HEIGHT, EN);

		expect(scale.bars[2]).toMatchObject({ date: '2026-07-03', totalMinutes: 33, label: 'Jul 3' });
	});
});
