// Thin wrapper around the /api/v1/auth/* endpoints (login-code signup/login).
// Same-origin single-container deploy (see docs/architecture.md), so the browser's default
// same-origin cookie handling is enough — no credentials: 'include' needed.

import { setLocale, t, toLocale } from '#lib/i18n/state.svelte.js';

const API = '/api/v1';

// A code is six digits and nothing else, so anything else in the field is formatting the user
// pasted, not part of the secret: a space out of the mail body, a dash, or the rest of the
// sentence the code was lifted from. Strip it rather than spending one of the five attempts on it.
function normalizeLoginCode(raw: string): string {
	return raw.replace(/\D/g, '').slice(0, 6);
}

export interface HouseholdSummary {
	id: string;
	memberCount: number;
	babyCount: number;
}

export interface MeResponse {
	id: string;
	email: string;
	name: string | null;
	language: string;
	household: HouseholdSummary | null;
}

export async function parseErrorMessage(res: Response): Promise<string> {
	try {
		const body = await res.json();
		if (body?.errors) {
			return Object.values(body.errors as Record<string, string[]>)
				.flat()
				.join(' ');
		}
		if (body?.title) {
			return body.title as string;
		}
	} catch {
		// fall through to generic message below
	}
	return `Request failed (${res.status}).`;
}

// Cached for the lifetime of this SPA session (this app runs with `ssr = false`, so a module
// singleton survives every client-side navigation, not just a single page) — the token doesn't
// change between mutations, so fetching it once removes a full round trip from every single
// write action. Caching the in-flight promise (not just the resolved value) means concurrent
// callers before the first fetch resolves share one request instead of firing duplicates.
let cachedAntiforgeryToken: Promise<string> | null = null;

async function fetchAntiforgeryToken(): Promise<string> {
	const res = await fetch(`${API}/auth/antiforgery`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	const body = (await res.json()) as { token: string };
	return body.token;
}

/** Fetches an antiforgery request token to echo back on CSRF-protected (cookie-auth) mutations.
 *  Cached after the first successful fetch; call `invalidateAntiforgeryToken()` to force a
 *  refetch on the next call. Prefer `csrfFetch` over calling this directly for mutations — it
 *  handles the stale-token retry automatically. */
export function getAntiforgeryToken(): Promise<string> {
	if (!cachedAntiforgeryToken) {
		// Clear the cache on failure too, so a transient fetch error doesn't poison every
		// subsequent call with the same rejected promise.
		cachedAntiforgeryToken = fetchAntiforgeryToken().catch((error: unknown) => {
			cachedAntiforgeryToken = null;
			throw error;
		});
	}
	return cachedAntiforgeryToken;
}

/** Clears the cached antiforgery token so the next `getAntiforgeryToken()` call refetches it. */
export function invalidateAntiforgeryToken(): void {
	cachedAntiforgeryToken = null;
}

const ANTIFORGERY_FAILURE_DETAIL = 'Antiforgery token validation failed.';

/** True if `res` is the `400` this app's `AntiforgeryEndpointFilter` returns when the request's
 *  `X-CSRF-TOKEN` doesn't match the antiforgery cookie — e.g. a cached token gone stale after the
 *  antiforgery cookie expired or was cleared, while this tab kept the old one. Distinct from an
 *  ordinary `400` validation failure, which never carries this `detail`. */
async function isAntiforgeryFailure(res: Response): Promise<boolean> {
	if (res.status !== 400) {
		return false;
	}
	try {
		const body = await res.clone().json();
		return body?.detail === ANTIFORGERY_FAILURE_DETAIL;
	} catch {
		return false;
	}
}

function fetchWithCsrfToken(url: string, init: RequestInit, token: string): Promise<Response> {
	return fetch(url, { ...init, headers: { ...init.headers, 'X-CSRF-TOKEN': token } });
}

/** Fetch wrapper for CSRF-protected (cookie-auth) mutations: attaches the cached antiforgery
 *  token, and if the server rejects it as stale, invalidates the cache and retries once with a
 *  fresh token — so a stale cached token self-heals instead of leaving every write 400ing until
 *  the user does a hard page reload. */
export async function csrfFetch(url: string, init: RequestInit = {}): Promise<Response> {
	const token = await getAntiforgeryToken();
	const res = await fetchWithCsrfToken(url, init, token);
	if (!(await isAntiforgeryFailure(res))) {
		return res;
	}
	invalidateAntiforgeryToken();
	const freshToken = await getAntiforgeryToken();
	return fetchWithCsrfToken(url, init, freshToken);
}

/** Emails a login code to the given address; creates the account if it doesn't exist yet.
 *  Returns nothing — the code reaches the user only through their mailbox, never through this
 *  response. */
export async function requestLoginCode(email: string): Promise<void> {
	const res = await fetch(`${API}/auth/request-code`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ email })
	});

	if (!res.ok) {
		// The server's own titles are English literals from the API layer; the cases a user
		// actually hits get a translated message instead.
		if (res.status === 502) {
			throw new Error(t().auth.errors.sendFailed);
		}
		if (res.status === 429) {
			throw new Error(t().auth.errors.tooManyRequests);
		}
		throw new Error(await parseErrorMessage(res));
	}
}

/** Exchanges an emailed login code for a signed-in session (sets the auth cookie). The email is
 *  sent alongside it because six digits are not unique across accounts. */
export async function verifyLoginCode(email: string, code: string): Promise<MeResponse> {
	const res = await fetch(`${API}/auth/verify`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		// Stripped here as well as in the UI: users paste codes with stray spaces or dashes, and
		// the server compares hashes, so any stray character is an authentication failure.
		body: JSON.stringify({ email, code: normalizeLoginCode(code) })
	});

	if (!res.ok) {
		if (res.status === 401) {
			throw new Error(t().auth.errors.invalidCode);
		}
		if (res.status === 429) {
			throw new Error(t().auth.errors.tooManyAttempts);
		}
		throw new Error(await parseErrorMessage(res));
	}

	invalidateMeCache();
	return adoptServerLocale(await res.json());
}

/** Adopts the signed-in user's saved `language` as the active locale.
 *
 *  Applied wherever a `MeResponse` arrives from the server, which makes the stored preference —
 *  not `localStorage`, and not the unauthenticated `sv` default — what a signed-in user actually
 *  sees. Without this, shipping a second locale would have switched every existing account (all of
 *  which stored `en`, the only option there used to be) to Swedish behind their back, while the
 *  Account picker went on reading "English" and would have flipped them back on the next Save.
 *
 *  Ignores a code this build has no dictionary for, rather than falling back to the default: a
 *  server that accepts a locale the client hasn't shipped yet should leave the UI where it is. */
function adoptServerLocale(me: MeResponse): MeResponse {
	const locale = toLocale(me.language);
	if (locale) {
		setLocale(locale);
	}
	return me;
}

async function fetchMe(): Promise<MeResponse | null> {
	const res = await fetch(`${API}/auth/me`);
	if (res.status === 401) {
		return null;
	}
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return adoptServerLocale(await res.json());
}

// `requireOnboardedBaby()` (guard.ts) calls `getMe()` on every single page navigation — Today,
// each log/* screen, every onboarding step — so an uncached version turns each navigation into an
// extra ~150ms+ round trip on top of that page's own data fetch (see GCP timing logs: sleep
// start/stop each carried a redundant /auth/me + /households/current pair). The signed-in
// identity barely changes within a session, so cache it for a short window; short (not
// indefinite, unlike `getAntiforgeryToken`) because `me` is real user data another tab/device
// could change, not an impersonal token. Every mutation that can change it below invalidates the
// cache immediately rather than waiting out the TTL.
const ME_CACHE_TTL_MS = 60_000;
let cachedMe: Promise<MeResponse | null> | null = null;
let cachedMeAt = 0;

/** Returns the signed-in user's email, or null if there's no active session. Cached for
 *  `ME_CACHE_TTL_MS`; call `invalidateMeCache()` after any mutation that changes the result. */
export function getMe(): Promise<MeResponse | null> {
	if (!cachedMe || Date.now() - cachedMeAt > ME_CACHE_TTL_MS) {
		cachedMeAt = Date.now();
		cachedMe = fetchMe().catch((error: unknown) => {
			cachedMe = null;
			throw error;
		});
	}
	return cachedMe;
}

/** Clears the cached `getMe()` result so the next call refetches. */
export function invalidateMeCache(): void {
	cachedMe = null;
}

/** Ends the current session. CSRF-protected: sends the antiforgery token in the X-CSRF-TOKEN header. */
export async function logout(): Promise<void> {
	const res = await csrfFetch(`${API}/auth/logout`, { method: 'POST' });
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateMeCache();
}

/** Sets the signed-in user's whole profile (name and language together — the backend treats
 *  `PATCH /auth/me` as a whole-profile replace, not a partial patch). CSRF-protected like
 *  logout. */
export async function updateMe(name: string, language: string): Promise<MeResponse> {
	const res = await csrfFetch(`${API}/auth/me`, {
		method: 'PATCH',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ name, language })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateMeCache();
	return adoptServerLocale(await res.json());
}

/** True when a signed-in user still needs to complete onboarding. */
export function needsOnboarding(me: MeResponse): boolean {
	return me.name === null;
}
