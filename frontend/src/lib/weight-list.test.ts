import { describe, expect, it } from 'vitest';
import { buildWeightRows } from '#lib/weight-list.js';
import type { Weight } from '#lib/weights.js';

// The backend returns weights oldest-first (`ORDER BY StartTime, CreatedAt, Id`), so these
// fixtures are written in that order.
function weight(measuredOn: string, grams: number, id = `${measuredOn}-${grams}`): Weight {
	return { id, measuredOn, grams, notes: null, loggedByName: null };
}

describe('buildWeightRows', () => {
	it('returns no rows for an empty history', () => {
		expect(buildWeightRows([])).toEqual([]);
	});

	it('flips the backend order to newest-first for display', () => {
		const rows = buildWeightRows([
			weight('2026-07-01', 3800),
			weight('2026-07-15', 4100),
			weight('2026-07-30', 4400)
		]);

		expect(rows.map((row) => row.weight.measuredOn)).toEqual([
			'2026-07-30',
			'2026-07-15',
			'2026-07-01'
		]);
	});

	it('gives each row its change since the previous measurement', () => {
		const rows = buildWeightRows([
			weight('2026-07-01', 3800),
			weight('2026-07-15', 4100),
			weight('2026-07-30', 4400)
		]);

		expect(rows.map((row) => row.deltaGrams)).toEqual([300, 300, null]);
	});

	it('gives the oldest measurement no delta', () => {
		const rows = buildWeightRows([weight('2026-07-01', 3800), weight('2026-07-15', 4100)]);

		expect(rows.at(-1)?.deltaGrams).toBeNull();
	});

	it('reports a loss as a negative delta', () => {
		const rows = buildWeightRows([weight('2026-07-01', 3800), weight('2026-07-15', 3720)]);

		expect(rows[0]?.deltaGrams).toBe(-80);
	});

	it('reports an unchanged weight as a zero delta, not as no delta', () => {
		const rows = buildWeightRows([weight('2026-07-01', 3800), weight('2026-07-15', 3800)]);

		expect(rows[0]?.deltaGrams).toBe(0);
	});

	it('compares same-date readings against each other, in the order the backend returned them', () => {
		const rows = buildWeightRows([
			weight('2026-07-01', 3000),
			weight('2026-07-30', 3000),
			weight('2026-07-30', 3100)
		]);

		expect(rows.map((row) => row.deltaGrams)).toEqual([100, 0, null]);
	});
});
