import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { EventResponse } from '#lib/events.js';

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

/** Hand-off slot for a session started on the Feed screen. Without it the breastfeed screen would
 *  refetch `/today` on mount purely to rediscover a session this device created a moment ago.
 *  Cleared on read, so a reload or a later visit falls back to the server rather than replaying a
 *  stale session — and a full page load drops it anyway, this being module state. */
let startedSession: BreastSessionResponse | null = null;

export function stashStartedSession(session: BreastSessionResponse): void {
	startedSession = session;
}

export function takeStartedSession(): BreastSessionResponse | null {
	const session = startedSession;
	startedSession = null;
	return session;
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
