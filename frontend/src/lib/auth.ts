// Thin wrapper around the /api/auth/* endpoints (magic-link signup/login).
// Same-origin single-container deploy (see docs/architecture.md), so the browser's default
// same-origin cookie handling is enough — no credentials: 'include' needed.

export interface RequestLinkResponse {
	token: string;
	magicLink: string;
}

export interface MeResponse {
	email: string;
}

async function parseErrorMessage(res: Response): Promise<string> {
	try {
		const body = await res.json();
		if (body?.errors) {
			return Object.values(body.errors as Record<string, string[]>).flat().join(' ');
		}
		if (body?.title) {
			return body.title as string;
		}
	} catch {
		// fall through to generic message below
	}
	return `Request failed (${res.status}).`;
}

/** Requests a magic link for the given email; creates the account if it doesn't exist yet. */
export async function requestMagicLink(email: string): Promise<RequestLinkResponse> {
	const res = await fetch('/api/auth/request-link', {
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
	const res = await fetch('/api/auth/verify', {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ token })
	});

	if (!res.ok) {
		throw new Error(res.status === 401 ? 'This link is invalid or has expired.' : await parseErrorMessage(res));
	}

	return res.json();
}

/** Returns the signed-in user's email, or null if there's no active session. */
export async function getMe(): Promise<MeResponse | null> {
	const res = await fetch('/api/auth/me');
	if (res.status === 401) {
		return null;
	}
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
	return res.json();
}

/** Ends the current session. */
export async function logout(): Promise<void> {
	const res = await fetch('/api/auth/logout', { method: 'POST' });
	if (!res.ok) {
		throw new Error(await parseErrorMessage(res));
	}
}
