import { getAntiforgeryToken, parseErrorMessage } from '$lib/auth';
import type { EventResponse } from '$lib/events';

const API = '/api/v1';

export async function logBottle(
	babyId: string,
	amountMl: number,
	notes?: string
): Promise<EventResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/babies/${babyId}/feeds/bottle`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({ amountMl, notes: notes ?? null })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
