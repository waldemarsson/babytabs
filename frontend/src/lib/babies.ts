import { getAntiforgeryToken, parseErrorMessage } from '$lib/auth';
import type { AvatarColor, HouseholdBaby } from '$lib/households';

const API = '/api/v1';

export async function addBaby(
	name: string,
	birthDate: string,
	avatarColor: AvatarColor
): Promise<HouseholdBaby> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/babies`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({ name, birthDate, avatarColor })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}
