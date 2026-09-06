import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { LeapMark } from '#lib/leap-schedule.js';

const API = '/api/v1';

/** One caregiver mark against one leap, as the backend returns it. */
export interface LeapMarkRecord {
	leapNumber: number;
	mark: LeapMark;
	markedAt: string;
	markedByName: string | null;
}

/**
 * Every mark recorded for a baby, keyed by leap number — the shape `buildLeapStates` takes.
 *
 * Leaps with no mark are simply absent: their status derives from the baby's age. The server
 * stores marks and nothing else, so this is the whole of what it knows about leaps.
 */
export async function getLeapMarks(babyId: string): Promise<Partial<Record<number, LeapMark>>> {
	const res = await fetch(`${API}/babies/${babyId}/leaps`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}

	const body: { marks: LeapMarkRecord[] } = await res.json();
	return Object.fromEntries(body.marks.map((record) => [record.leapNumber, record.mark]));
}

/** The same response, unreduced — for the overview, which attributes each mark to whoever set it. */
export async function listLeapMarks(babyId: string): Promise<LeapMarkRecord[]> {
	const res = await fetch(`${API}/babies/${babyId}/leaps`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}

	const body: { marks: LeapMarkRecord[] } = await res.json();
	return body.marks;
}

/** Records or replaces the mark on one leap. CSRF-protected, like every other mutation. */
export async function setLeapMark(
	babyId: string,
	leapNumber: number,
	mark: LeapMark
): Promise<LeapMarkRecord> {
	const res = await csrfFetch(`${API}/babies/${babyId}/leaps/${leapNumber}`, {
		method: 'PUT',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ mark })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

/** Returns a leap to its age-derived status. Idempotent server-side, so a double tap is harmless. */
export async function clearLeapMark(babyId: string, leapNumber: number): Promise<void> {
	const res = await csrfFetch(`${API}/babies/${babyId}/leaps/${leapNumber}`, { method: 'DELETE' });
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
}
