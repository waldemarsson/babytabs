import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { DiaperSize, DiaperType } from '#lib/types.js';

const API = '/api/v1';

export type BreastSideName = 'left' | 'right';

export interface SleepSummary {
	eventId: string | null;
	isActive: boolean;
	startedAt: string;
	endedAt: string | null;
	durationMinutes: number | null;
}

export interface DiaperSummary {
	diaperType: DiaperType;
	size: DiaperSize | null;
	at: string;
}

export type FeedSummary =
	| { kind: 'bottle'; at: string; amountMl: number }
	| {
			kind: 'breastfeed';
			eventId: string | null;
			at: string;
			isActive: boolean;
			leftMinutes: number;
			rightMinutes: number;
			currentSide: BreastSideName | null;
			currentSideStartedAt: string | null;
			isPaused: boolean;
	  };

export interface DiaperCounts {
	total: number;
	pee: number;
	poop: number;
	empty: number;
}

/** The requested Stockholm date's vitamin D dose, or `null` when no non-deleted dose exists for
 *  that date — mirrors the backend's `VitaminDSummaryResponse`. */
export interface VitaminDSummary {
	eventId: string;
	at: string;
	loggedByName: string | null;
}

export interface TodayResponse {
	lastSleep: SleepSummary | null;
	lastFeed: FeedSummary | null;
	lastDiaper: DiaperSummary | null;
	suggestedNextBreastSide: BreastSideName | null;
	diaperCounts: DiaperCounts;
	vitaminD: VitaminDSummary | null;
}

/** One side segment of a breastfeeding session. `endedAt` is null only for the open segment of an
 *  active session — the edit path rejects an unclosed segment. */
export interface BreastSegment {
	side: BreastSideName;
	startedAt: string;
	endedAt: string | null;
}

export type EventDetailResponse =
	| { kind: 'sleep'; durationMinutes: number; isActive: boolean }
	| { kind: 'bottle'; amountMl: number }
	| {
			kind: 'breastfeed';
			durationMinutes: number;
			leftMinutes: number;
			rightMinutes: number;
			isActive: boolean;
			/** The session's segments, oldest first. The minute totals above can't be reversed back
			 *  into these — they say nothing about ordering or where the pauses fell — so the edit
			 *  screen prefills from here rather than from a second fetch. */
			segments: BreastSegment[];
	  }
	| { kind: 'diaper'; diaperType: DiaperType; size: DiaperSize | null }
	| { kind: 'vitaminD'; drops: number };

export interface EventResponse {
	id: string;
	type: 'sleep' | 'bottle' | 'breast' | 'diaper' | 'vitaminD';
	startTime: string;
	endTime: string | null;
	notes: string | null;
	detail: EventDetailResponse;
	loggedByName: string | null;
	/** Minutes of this event inside the requested day. Served only by `getEvents` (`/events?date=`)
	 *  and only for sleep and breastfeed: a session crossing Stockholm midnight is listed on every
	 *  day it overlaps, each copy carrying just that day's share (a running one clipped to the
	 *  server's now). `null` for the instant kinds and on every mutation response. */
	dayMinutes: number | null;
}

/** `date` scopes the day-scoped part of the summary — `diaperCounts` — to that Stockholm calendar
 *  date. A caller rendering a timeline alongside it passes the same date it fetched the timeline
 *  for, so the count and the rows beneath it cannot describe different days when the device and
 *  server clocks disagree. Omit it when only the not-day-scoped fields (`lastSleep`, `lastFeed`,
 *  `lastDiaper`) are read; the server then answers for its own Stockholm today. */
export async function getToday(babyId: string, date?: string): Promise<TodayResponse> {
	const query = date ? `?date=${date}` : '';
	const res = await fetch(`${API}/babies/${babyId}/today${query}`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function getEvents(babyId: string, date: string): Promise<EventResponse[]> {
	const res = await fetch(`${API}/babies/${babyId}/events?date=${date}`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export interface EditEventRequest {
	startTime?: string;
	endTime?: string;
	notes?: string;
	pee?: boolean;
	poop?: boolean;
	size?: DiaperSize | null;
	amountMl?: number;
	measuredOn?: string;
	grams?: number;
	/** Replaces a completed breastfeed session's segments wholesale, which also re-derives that
	 *  event's start and end. A breastfeed's timing is edited only through this list — `startTime`
	 *  and `endTime` are rejected for every feed. Every submitted segment must be closed. */
	segments?: { side: BreastSideName; startedAt: string; endedAt: string }[];
}

export async function editEvent(
	eventId: string,
	request: EditEventRequest
): Promise<EventResponse> {
	const res = await csrfFetch(`${API}/events/${eventId}`, {
		method: 'PATCH',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify(request)
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function deleteEvent(eventId: string): Promise<void> {
	const res = await csrfFetch(`${API}/events/${eventId}`, {
		method: 'DELETE',
		headers: { 'Content-Type': 'application/json' }
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
}
