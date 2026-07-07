// Thin wrapper around the /api/v1/auth/* endpoints (magic-link signup/login).
// Same-origin single-container deploy (see docs/architecture.md), so the browser's default
// same-origin cookie handling is enough — no credentials: 'include' needed.

const API = '/api/v1';

export interface RequestLinkResponse {
	token: string;
	magicLink: string;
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
	timezone: string;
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
 *  `X-CSRF-TOKEN` doesn't match the antiforgery cookie — e.g. a cached token gone stale after
 *  the antiforgery cookie rotated (a Cloud Run cold start is a realistic trigger, since this app
 *  scales to zero and doesn't persist a Data Protection key ring). Distinct from an ordinary
 *  `400` validation failure, which never carries this `detail`. */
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

/** Requests a magic link for the given email; creates the account if it doesn't exist yet. */
export async function requestMagicLink(email: string): Promise<RequestLinkResponse> {
	const res = await fetch(`${API}/auth/request-link`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ email })
	});

	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}

	return res.json();
}

/** Exchanges a raw magic-link token for a signed-in session (sets the auth cookie). */
export async function verifyMagicLink(token: string): Promise<MeResponse> {
	const res = await fetch(`${API}/auth/verify`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ token })
	});

	if (!res.ok) {
		throw new Error(
			res.status === 401 ? 'This link is invalid or has expired.' : await parseErrorMessage(res)
		);
	}

	invalidateMeCache();
	return res.json();
}

async function fetchMe(): Promise<MeResponse | null> {
	const res = await fetch(`${API}/auth/me`);
	if (res.status === 401) {
		return null;
	}
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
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

/** Sets the signed-in user's whole profile (name, language, timezone together — the backend
 *  treats `PATCH /auth/me` as a whole-profile replace, not a partial patch). CSRF-protected like
 *  logout. */
export async function updateMe(
	name: string,
	language: string,
	timezone: string
): Promise<MeResponse> {
	const res = await csrfFetch(`${API}/auth/me`, {
		method: 'PATCH',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ name, language, timezone })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	invalidateMeCache();
	return res.json();
}

/** True when a signed-in user still needs to complete onboarding. */
export function needsOnboarding(me: MeResponse): boolean {
	return me.name === null;
}
