import { csrfFetch, parseErrorMessage } from '#lib/auth.js';

const API = '/api/v1';

/** A single logged weight measurement. Carries no time — `measuredOn` is a `YYYY-MM-DD` calendar
 *  date, matching the backend's `WeightResponse` (the growth screen must never show a time). */
export interface Weight {
	id: string;
	measuredOn: string;
	grams: number;
	notes: string | null;
	loggedByName: string | null;
}

/** All of a baby's weights, oldest first, as the backend returns them. */
export async function listWeights(babyId: string): Promise<Weight[]> {
	const res = await fetch(`${API}/babies/${babyId}/weights`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

/** Logs a new weight measurement for a baby. */
export async function logWeight(
	babyId: string,
	measuredOn: string,
	grams: number
): Promise<Weight> {
	const res = await csrfFetch(`${API}/babies/${babyId}/weights`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ measuredOn, grams, notes: null })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
