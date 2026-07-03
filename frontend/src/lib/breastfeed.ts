import { getAntiforgeryToken, parseErrorMessage } from '$lib/auth';
import type { EventResponse } from '$lib/events';

const API = '/api/v1';

export type BreastSide = 'left' | 'right';

export interface BreastSessionResponse {
	eventId: string;
	isActive: boolean;
	leftMinutes: number;
	rightMinutes: number;
	currentSide: BreastSide | null;
	currentSideStartedAt: string | null;
}

export async function startBreastfeed(
	babyId: string,
	side: BreastSide
): Promise<BreastSessionResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/babies/${babyId}/feeds/breast/start`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({ side })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function switchBreastfeedSide(eventId: string): Promise<BreastSessionResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/events/${eventId}/feeds/breast/switch`, {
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

export async function finishBreastfeed(eventId: string): Promise<EventResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/events/${eventId}/feeds/breast/finish`, {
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

export async function getBreastRecommendation(babyId: string): Promise<BreastSide | null> {
	const res = await fetch(`${API}/babies/${babyId}/feeds/breast/recommendation`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	const body = (await res.json()) as { side: BreastSide | null };
	return body.side;
}
