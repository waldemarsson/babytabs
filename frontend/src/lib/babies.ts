import { csrfFetch, parseErrorMessage } from '$lib/auth';
import { invalidateHouseholdCache, type AvatarColor, type HouseholdBaby } from '$lib/households';

const API = '/api/v1';

export async function addBaby(
	name: string,
	birthDate: string,
	avatarColor: AvatarColor
): Promise<HouseholdBaby> {
	const res = await csrfFetch(`${API}/babies`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ name, birthDate, avatarColor })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	return res.json();
}
