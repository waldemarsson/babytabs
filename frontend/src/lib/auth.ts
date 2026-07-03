// Thin wrapper around the /api/v1/auth/* endpoints (magic-link signup/login).
// Same-origin single-container deploy (see docs/architecture.md), so the browser's default
// same-origin cookie handling is enough — no credentials: 'include' needed.

const API = '/api/v1';

export interface RequestLinkResponse {
	token: string;
	magicLink: string;
}

export interface MeResponse {
	email: string;
	name: string | null;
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

/** Fetches an antiforgery request token to echo back on CSRF-protected (cookie-auth) mutations. */
export async function getAntiforgeryToken(): Promise<string> {
	const res = await fetch(`${API}/auth/antiforgery`);
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	const body = (await res.json()) as { token: string };
	return body.token;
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

	return res.json();
}

/** Returns the signed-in user's email, or null if there's no active session. */
export async function getMe(): Promise<MeResponse | null> {
	const res = await fetch(`${API}/auth/me`);
	if (res.status === 401) {
		return null;
	}
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

/** Ends the current session. CSRF-protected: sends the antiforgery token in the X-CSRF-TOKEN header. */
export async function logout(): Promise<void> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/auth/logout`, {
		method: 'POST',
		headers: { 'X-CSRF-TOKEN': csrfToken }
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
}

/** Sets the signed-in user's display name. CSRF-protected like logout. */
export async function updateName(name: string): Promise<MeResponse> {
	const csrfToken = await getAntiforgeryToken();
	const res = await fetch(`${API}/auth/me`, {
		method: 'PATCH',
		headers: {
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': csrfToken
		},
		body: JSON.stringify({ name })
	});
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

/** True when a signed-in user still needs to complete onboarding. */
export function needsOnboarding(me: MeResponse): boolean {
	return me.name === null;
}
