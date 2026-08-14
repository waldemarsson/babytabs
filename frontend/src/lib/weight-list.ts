// Pure row math for the growth screen's weight list — no Svelte, no DOM. `charts/weight/+page.svelte`
// renders what this module computes.

import type { Weight } from '#lib/weights.js';

/** One row of the weight list: the measurement plus how much it changed. */
export interface WeightRow {
	weight: Weight;
	/** Grams gained (positive) or lost (negative) since the measurement before it, or `null` for
	 *  the oldest measurement, which has nothing to compare against. */
	deltaGrams: number | null;
}

/** Pairs each of a baby's weights with its change since the previous measurement, and flips the
 *  list newest-first for display.
 *
 *  Sequence comes from the order the backend returns (oldest-first, `ORDER BY StartTime, CreatedAt,
 *  Id`), not from `measuredOn` alone: a weight carries a calendar date and no time, so two readings
 *  on the same date are only separated by that ordering. Each row is therefore compared against its
 *  immediate neighbour in that sequence, same date or not.
 */
export function buildWeightRows(weights: Weight[]): WeightRow[] {
	return weights
		.map((weight, index) => {
			const previous = weights[index - 1];
			return { weight, deltaGrams: previous ? weight.grams - previous.grams : null };
		})
		.reverse();
}
