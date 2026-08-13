import { parseErrorMessage } from '#lib/auth.js';
import type { BreastfeedingDay } from '#lib/breastfeeding-chart.js';

const API = '/api/v1';

/** The supported trailing-range lengths for the Growth breastfeeding history chart — matches the
 *  backend's `days` query parameter, which rejects any other value. */
export type BreastfeedingHistoryDays = 7 | 30 | 90;

// Re-exported (not redeclared) from `breastfeeding-chart.ts`, which needs this shape for its pure
// geometry math and is built independently of this fetch wrapper — see that module's header
// comment. This keeps exactly one definition of the shape.
export type { BreastfeedingDay };

/** One baby's daily completed-breastfeeding totals for the trailing `days` calendar days ending on
 *  `endDate` (a `YYYY-MM-DD` Stockholm calendar date — see `appDateString`), oldest first. Always
 *  one row per day in range, including zero-total days. */
export async function listBreastfeedingHistory(
	babyId: string,
	endDate: string,
	days: BreastfeedingHistoryDays
): Promise<BreastfeedingDay[]> {
	const res = await fetch(
		`${API}/babies/${babyId}/feeds/breast/history?endDate=${endDate}&days=${days}`
	);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
