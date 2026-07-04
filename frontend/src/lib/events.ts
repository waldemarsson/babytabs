import { getAntiforgeryToken, parseErrorMessage } from '$lib/auth';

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
	diaperType: 'pee' | 'poop' | 'both' | 'nothing';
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
	  };

export interface DiaperCounts {
	total: number;
	pee: number;
	poop: number;
	nothing: number;
}

export interface TodayResponse {
	lastSleep: SleepSummary | null;
	lastFeed: FeedSummary | null;
	lastDiaper: DiaperSummary | null;
	suggestedNextBreastSide: BreastSideName | null;
	diaperCounts: DiaperCounts;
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
	  }
	| { kind: 'diaper'; diaperType: 'pee' | 'poop' | 'both' | 'nothing' };

export interface EventResponse {
	id: string;
	type: 'sleep' | 'feed' | 'diaper';
	startTime: string;
	endTime: string | null;
	notes: string | null;
	detail: EventDetailResponse;
	loggedByName: string | null;
}

export async function getToday(babyId: string): Promise<TodayResponse> {
	const res = await fetch(`${API}/babies/${babyId}/today`);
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
	amountMl?: number;
}

export async function editEvent(
	eventId: string,
	request: EditEventRequest
): Promise<EventResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/events/${eventId}`, {
		method: 'PATCH',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify(request)
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function deleteEvent(eventId: string): Promise<void> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/events/${eventId}`, {
		method: 'DELETE',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		}
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
}
