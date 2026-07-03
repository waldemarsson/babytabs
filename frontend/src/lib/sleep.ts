import { getAntiforgeryToken, parseErrorMessage } from '$lib/auth';
import type { EventResponse } from '$lib/events';

const API = '/api/v1';

export async function startSleep(babyId: string): Promise<EventResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/babies/${babyId}/sleep/start`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function stopSleep(eventId: string): Promise<EventResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/events/${eventId}/sleep/stop`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
