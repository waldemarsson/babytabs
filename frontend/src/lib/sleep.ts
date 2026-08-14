import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { EventResponse } from '#lib/events.js';

const API = '/api/v1';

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
