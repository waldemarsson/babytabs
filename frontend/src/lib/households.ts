import { getAntiforgeryToken, parseErrorMessage } from '$lib/auth';

const API = '/api/v1';

export type AvatarColor = 'sage' | 'peach' | 'blue' | 'lavender';

export interface Member {
	userId: string;
	name: string | null;
	isAdmin: boolean;
}

export interface HouseholdBaby {
	id: string;
	name: string;
	birthDate: string;
	avatarColor: AvatarColor;
}

export interface HouseholdResponse {
	id: string;
	inviteCode: string;
	members: Member[];
	babies: HouseholdBaby[];
}

export async function getCurrentHousehold(): Promise<HouseholdResponse | null> {
	const res = await fetch(`${API}/households/current`);
	if (res.status === 404) {
		return null;
	}
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function createHousehold(): Promise<HouseholdResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/households`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function joinHousehold(code: string): Promise<HouseholdResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/households/join`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({ code })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

export async function rotateInviteCode(): Promise<string> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/households/invite`, {
		method: 'POST',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	const body = (await res.json()) as { inviteCode: string };
	return body.inviteCode;
}
