import { csrfFetch, invalidateMeCache, parseErrorMessage } from '#lib/auth.js';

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
	/** Expected due date, or null when none was given. The origin the development-leap timeline is
	 *  measured from — see `leap-schedule.ts`'s `leapOrigin`. */
	dueDate: string | null;
	avatarColor: AvatarColor;
}

/** What the household tracks, and when its vitamin D dose is flagged late. Presentation
 *  configuration only — the API keeps accepting events for a type whose toggle is off, so nothing
 *  here can strand a caregiver mid-flow or reject a stale client's write. */
export interface HouseholdPreferences {
	trackSleep: boolean;
	trackFeed: boolean;
	trackDiaper: boolean;
	trackVitaminD: boolean;
	/** Whether the development surface is offered at all — hides both the Today block and the
	 *  development screen, weekly notes and leaps alike. Existing leap marks are retained, not
	 *  deleted, so switching it back on restores them. */
	trackDevelopment: boolean;
	/** Whether an unlogged dose warns at all — independent of `trackVitaminD`, so a household can
	 *  keep the tile and drop the nag. */
	vitaminDWarningEnabled: boolean;
	/** The app-timezone clock hour (0–23) from which an unlogged dose is flagged late. */
	vitaminDWarningHour: number;
}

export interface HouseholdResponse {
	id: string;
	inviteCode: string;
	members: Member[];
	babies: HouseholdBaby[];
	preferences: HouseholdPreferences;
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

/** Replaces the household's tracking preferences wholesale — the caller always holds the full set,
 *  and last-write-wins keeps two caregivers editing at once easy to reason about. Invalidates the
 *  household cache so the Today screen picks the change up on its next load rather than serving
 *  the pre-save copy for up to a minute. */
export async function saveHouseholdPreferences(
	preferences: HouseholdPreferences
): Promise<HouseholdResponse> {
	const res = await csrfFetch(`${API}/households/current/preferences`, {
		method: 'PUT',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify(preferences)
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateHouseholdCache();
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
