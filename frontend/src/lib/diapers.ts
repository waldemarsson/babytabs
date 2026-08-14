import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { EventResponse } from '#lib/events.js';
import type { DiaperVariation } from '#lib/types.js';

const API = '/api/v1';

export const DIAPER_VARIATIONS: DiaperVariation[] = [
	{ diaperType: 'pee', size: 'small' },
	{ diaperType: 'pee', size: 'large' },
	{ diaperType: 'poop', size: 'small' },
	{ diaperType: 'poop', size: 'large' },
	{ diaperType: 'both', size: 'small' },
	{ diaperType: 'both', size: 'large' },
	{ diaperType: 'empty', size: null }
];

/** Maps one of the seven fixed UI choices to the API's structured diaper write shape. */
export function diaperVariationToRequest(variation: DiaperVariation): {
	pee: boolean;
	poop: boolean;
	size: DiaperVariation['size'];
} {
	switch (variation.diaperType) {
		case 'pee':
			return { pee: true, poop: false, size: variation.size };
		case 'poop':
			return { pee: false, poop: true, size: variation.size };
		case 'both':
			return { pee: true, poop: true, size: variation.size };
		case 'empty':
			return { pee: false, poop: false, size: null };
	}
}

export async function logDiaper(
	babyId: string,
	variation: DiaperVariation,
	notes?: string
): Promise<EventResponse> {
	const request = diaperVariationToRequest(variation);
	const res = await csrfFetch(`${API}/babies/${babyId}/diapers`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ ...request, notes: notes ?? null })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
