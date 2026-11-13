import { parseErrorMessage } from '#lib/auth.js';
import type { DailyDurationDay } from '#lib/daily-duration-chart.js';

const API = '/api/v1';

/** The supported trailing-range lengths for the Growth breastfeeding history chart — matches the
 *  backend's `days` query parameter, which rejects any other value. */
export type BreastfeedingHistoryDays = 7 | 30 | 90;

/** One day of the breastfeeding history — an alias (not a redeclaration) of the shared
 *  `daily-duration-chart.ts` shape, so there is exactly one definition. */
export type BreastfeedingDay = DailyDurationDay;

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
