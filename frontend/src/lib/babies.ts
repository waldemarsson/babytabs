import { csrfFetch, invalidateMeCache, parseErrorMessage } from '#lib/auth.js';
import { invalidateHouseholdCache, type AvatarColor, type HouseholdBaby } from '#lib/households.js';

const API = '/api/v1';

export async function addBaby(
	name: string,
	birthDate: string,
	dueDate: string | null,
	avatarColor: AvatarColor
): Promise<HouseholdBaby> {
	const res = await csrfFetch(`${API}/babies`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ name, birthDate, dueDate, avatarColor })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	invalidateMeCache();
	return res.json();
}

/** Updates a baby's profile fields. CSRF-protected like `addBaby`. */
export async function updateBaby(
	babyId: string,
	name: string,
	birthDate: string,
	dueDate: string | null,
	avatarColor: AvatarColor
): Promise<HouseholdBaby> {
	const res = await csrfFetch(`${API}/babies/${babyId}`, {
		method: 'PATCH',
		headers: { 'Content-Type': 'application/json' },
		// Sent even when null: this is a whole-profile replace, so omitting it would be
		// indistinguishable from clearing it.
		body: JSON.stringify({ name, birthDate, dueDate, avatarColor })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	return res.json();
}

/** Removes a baby. CSRF-protected like `addBaby`. */
export async function removeBaby(babyId: string): Promise<void> {
	const res = await csrfFetch(`${API}/babies/${babyId}`, { method: 'DELETE' });
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	invalidateMeCache();
}
