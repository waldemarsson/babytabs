import { csrfFetch, parseErrorMessage } from '$lib/auth';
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
	isPaused: boolean;
}

export async function startBreastfeed(
	babyId: string,
	side: BreastSide
): Promise<BreastSessionResponse> {
	const res = await csrfFetch(`${API}/babies/${babyId}/feeds/breast/start`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ side })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function switchBreastfeedSide(eventId: string): Promise<BreastSessionResponse> {
	const res = await csrfFetch(`${API}/events/${eventId}/feeds/breast/switch`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function pauseBreastfeed(eventId: string): Promise<BreastSessionResponse> {
	const res = await csrfFetch(`${API}/events/${eventId}/feeds/breast/pause`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function resumeBreastfeed(eventId: string): Promise<BreastSessionResponse> {
	const res = await csrfFetch(`${API}/events/${eventId}/feeds/breast/resume`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function finishBreastfeed(eventId: string): Promise<EventResponse> {
	const res = await csrfFetch(`${API}/events/${eventId}/feeds/breast/finish`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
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
