import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { DailyDurationDay } from '#lib/daily-duration-chart.js';
import type { EventResponse } from '#lib/events.js';

const API = '/api/v1';

/** The supported trailing-range lengths for the Charts sleep history — matches the backend's `days`
 *  query parameter, which rejects any other value. */
export type SleepHistoryDays = 7 | 30 | 90;

/** One day of the sleep history — an alias (not a redeclaration) of the shared
 *  `daily-duration-chart.ts` shape, so there is exactly one definition. */
export type SleepDay = DailyDurationDay;

export async function startSleep(babyId: string): Promise<EventResponse> {
	const res = await csrfFetch(`${API}/babies/${babyId}/sleep/start`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function stopSleep(eventId: string): Promise<EventResponse> {
	const res = await csrfFetch(`${API}/events/${eventId}/sleep/stop`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

/** One baby's daily completed-sleep totals for the trailing `days` calendar days ending on
 *  `endDate` (a `YYYY-MM-DD` Stockholm calendar date — see `appDateString`), oldest first. Always one
 *  row per day in range, including zero-total days; a sleep crossing midnight is split between the
 *  days, and a still-running sleep is not counted. */
export async function listSleepHistory(
	babyId: string,
	endDate: string,
	days: SleepHistoryDays
): Promise<SleepDay[]> {
	const res = await fetch(`${API}/babies/${babyId}/sleep/history?endDate=${endDate}&days=${days}`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
