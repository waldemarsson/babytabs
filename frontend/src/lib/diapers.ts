import { getAntiforgeryToken, parseErrorMessage } from '$lib/auth';
import type { EventResponse } from '$lib/events';
import type { DiaperType } from '$lib/mock/state.svelte';

const API = '/api/v1';

// mvp.md §10.2's mapping table — the UI's four-tile pick maps onto the two booleans the backend
// stores.
const DIAPER_TYPE_BOOLEANS: Record<DiaperType, { pee: boolean; poop: boolean }> = {
	pee: { pee: true, poop: false },
	poop: { pee: false, poop: true },
	both: { pee: true, poop: true },
	nothing: { pee: false, poop: false }
};

export function diaperTypeToBooleans(type: DiaperType): { pee: boolean; poop: boolean } {
	return DIAPER_TYPE_BOOLEANS[type];
}

export async function logDiaper(
	babyId: string,
	pee: boolean,
	poop: boolean,
	notes?: string
): Promise<EventResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/babies/${babyId}/diapers`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({ pee, poop, notes: notes ?? null })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
