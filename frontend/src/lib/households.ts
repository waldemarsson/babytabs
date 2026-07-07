import { csrfFetch, invalidateMeCache, parseErrorMessage } from '$lib/auth';

const API = '/api/v1';

export type AvatarColor = 'sage' | 'peach' | 'blue' | 'lavender';

export interface Member {
	userId: string;
	name: string | null;
	isAdmin: boolean;
	joinedAt: string;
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

async function fetchCurrentHousehold(): Promise<HouseholdResponse | null> {
	const res = await fetch(`${API}/households/current`);
	if (res.status === 404) {
		return null;
	}
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

// Same rationale as `getMe`'s cache in auth.ts: `requireOnboardedBaby()` calls this on every page
// navigation, so an uncached fetch adds a redundant round trip to every sleep/feed/diaper action.
// Short TTL, not indefinite — another caregiver's device can add a baby or member to this same
// household. Every mutation below invalidates immediately rather than waiting out the TTL.
const HOUSEHOLD_CACHE_TTL_MS = 60_000;
let cachedHousehold: Promise<HouseholdResponse | null> | null = null;
let cachedHouseholdAt = 0;

/** Returns the caller's current household, or null if they haven't joined/created one yet.
 *  Cached for `HOUSEHOLD_CACHE_TTL_MS`; call `invalidateHouseholdCache()` after any mutation that
 *  changes the result (membership, invite code, or baby list). */
export function getCurrentHousehold(): Promise<HouseholdResponse | null> {
	if (!cachedHousehold || Date.now() - cachedHouseholdAt > HOUSEHOLD_CACHE_TTL_MS) {
		cachedHouseholdAt = Date.now();
		cachedHousehold = fetchCurrentHousehold().catch((error: unknown) => {
			cachedHousehold = null;
			throw error;
		});
	}
	return cachedHousehold;
}

/** Clears the cached `getCurrentHousehold()` result so the next call refetches. */
export function invalidateHouseholdCache(): void {
	cachedHousehold = null;
}

export async function createHousehold(): Promise<HouseholdResponse> {
	const res = await csrfFetch(`${API}/households`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	invalidateMeCache();
	return res.json();
}

export async function joinHousehold(code: string): Promise<HouseholdResponse> {
	const res = await csrfFetch(`${API}/households/join`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ code })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	invalidateMeCache();
	return res.json();
}

export async function rotateInviteCode(): Promise<string> {
	const res = await csrfFetch(`${API}/households/invite`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	const body = (await res.json()) as { inviteCode: string };
	return body.inviteCode;
}

/** Leaves the caller's own household (auto-promotes the earliest-joined remaining member to
 *  admin server-side if the caller was admin). CSRF-protected. */
export async function leaveHousehold(): Promise<void> {
	const res = await csrfFetch(`${API}/households/leave`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({})
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	invalidateMeCache();
}

/** Removes another member from the caller's household (admin-only, enforced server-side).
 *  CSRF-protected. */
export async function removeMember(userId: string): Promise<void> {
	const res = await csrfFetch(`${API}/households/members/${userId}`, { method: 'DELETE' });
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	invalidateMeCache();
}

/** Deletes the caller's household (and its babies) — only succeeds when the caller is admin and
 *  the sole remaining member, enforced server-side. CSRF-protected. */
export async function deleteHousehold(): Promise<void> {
	const res = await csrfFetch(`${API}/households`, { method: 'DELETE' });
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
	invalidateMeCache();
}
