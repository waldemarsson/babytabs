import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { EventResponse } from '#lib/events.js';

const API = '/api/v1';

export async function logBottle(
	babyId: string,
	amountMl: number,
	notes?: string
): Promise<EventResponse> {
	const res = await csrfFetch(`${API}/babies/${babyId}/feeds/bottle`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ amountMl, notes: notes ?? null })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
