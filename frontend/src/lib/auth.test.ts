import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
	csrfFetch,
	getAntiforgeryToken,
	getMe,
	invalidateAntiforgeryToken,
	invalidateMeCache,
	needsOnboarding,
	parseErrorMessage,
	type MeResponse
} from '#lib/auth.js';
import { getLocale, setLocale } from '#lib/i18n/state.svelte.js';

const ANTIFORGERY_URL = '/api/v1/auth/antiforgery';
const ME_URL = '/api/v1/auth/me';
const ME_CACHE_TTL_MS = 60_000;

// The exact `detail` this app's AntiforgeryEndpointFilter returns; anything else is an ordinary
// 400 and must not trigger the retry.
const ANTIFORGERY_FAILURE_DETAIL = 'Antiforgery token validation failed.';

function jsonResponse(body: unknown, status = 200): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: { 'Content-Type': 'application/json' }
	});
}

function me(overrides: Partial<MeResponse> = {}): MeResponse {
	return {
		id: 'u1',
		email: 'ada@example.com',
		name: 'Ada',
		language: 'en',
		household: { id: 'h1', memberCount: 2, babyCount: 1 },
		...overrides
	};
}

// Both module-level caches survive between tests in this file, so every test starts from a known
// cold state — otherwise the suite passes in isolation and fails in sequence.
beforeEach(() => {
	invalidateAntiforgeryToken();
	invalidateMeCache();
});

afterEach(() => {
	vi.unstubAllGlobals();
	vi.useRealTimers();
});

describe('parseErrorMessage', () => {
	it('joins every validation error in the problem details', async () => {
		const res = jsonResponse(
			{ errors: { Email: ['Required.', 'Invalid.'], Name: ['Too short.'] } },
			400
		);

		expect(await parseErrorMessage(res)).toBe('Required. Invalid. Too short.');
	});

	it('falls back to the problem title when there are no field errors', async () => {
		const res = jsonResponse({ title: 'Baby not found' }, 404);

		expect(await parseErrorMessage(res)).toBe('Baby not found');
	});

	it('reports the status when the body is not JSON at all', async () => {
		const res = new Response('<html>502 Bad Gateway</html>', { status: 502 });

		expect(await parseErrorMessage(res)).toBe('Request failed (502).');
	});

	it('reports the status when the body is JSON but carries neither shape', async () => {
		expect(await parseErrorMessage(jsonResponse({ unexpected: true }, 418))).toBe(
			'Request failed (418).'
		);
	});
});

describe('getAntiforgeryToken', () => {
	it('fetches the token once and caches it for the session', async () => {
		const fetchMock = vi.fn(async () => jsonResponse({ token: 'tok-1' }));
		vi.stubGlobal('fetch', fetchMock);

		expect(await getAntiforgeryToken()).toBe('tok-1');
		expect(await getAntiforgeryToken()).toBe('tok-1');
		expect(fetchMock).toHaveBeenCalledTimes(1);
	});

	it('shares one request between callers that arrive before it resolves', async () => {
		const fetchMock = vi.fn(async () => jsonResponse({ token: 'tok-1' }));
		vi.stubGlobal('fetch', fetchMock);

		await Promise.all([getAntiforgeryToken(), getAntiforgeryToken(), getAntiforgeryToken()]);

		expect(fetchMock).toHaveBeenCalledTimes(1);
	});

	it('refetches after invalidation', async () => {
		let issued = 0;
		vi.stubGlobal(
			'fetch',
			vi.fn(async () => jsonResponse({ token: `tok-${++issued}` }))
		);

		expect(await getAntiforgeryToken()).toBe('tok-1');
		invalidateAntiforgeryToken();
		expect(await getAntiforgeryToken()).toBe('tok-2');
	});

	// A rejected promise left in the cache would poison every later call with the same failure.
	it('clears the cache when the fetch fails, so the next call retries', async () => {
		const fetchMock = vi
			.fn<() => Promise<Response>>()
			.mockRejectedValueOnce(new Error('offline'))
			.mockResolvedValueOnce(jsonResponse({ token: 'tok-1' }));
		vi.stubGlobal('fetch', fetchMock);

		await expect(getAntiforgeryToken()).rejects.toThrow('offline');
		expect(await getAntiforgeryToken()).toBe('tok-1');
	});

	it('throws the server message when the token endpoint errors', async () => {
		vi.stubGlobal(
			'fetch',
			vi.fn(async () => jsonResponse({ title: 'Service unavailable' }, 503))
		);

		await expect(getAntiforgeryToken()).rejects.toThrow('Service unavailable');
	});
});

describe('csrfFetch', () => {
	/** Serves fresh antiforgery tokens, and returns the queued responses for the target URL. */
	function stubFetch(targetResponses: Response[]) {
		let issued = 0;
		// Typed with the full fetch signature so `mock.calls` carries the `init` the assertions
		// read, even though the implementation only branches on the URL.
		const fetchMock = vi.fn<(url: string, init?: RequestInit) => Promise<Response>>(async (url) => {
			if (url === ANTIFORGERY_URL) {
				return jsonResponse({ token: `tok-${++issued}` });
			}
			return targetResponses.shift() ?? jsonResponse({ unexpected: true }, 500);
		});
		vi.stubGlobal('fetch', fetchMock);
		return fetchMock;
	}

	/** The `init` of each call to the target URL, in order — antiforgery fetches filtered out. */
	function targetInits(fetchMock: ReturnType<typeof stubFetch>): RequestInit[] {
		return fetchMock.mock.calls
			.filter(([url]) => url !== ANTIFORGERY_URL)
			.map(([, init]) => init ?? {});
	}

	it('attaches the token and preserves the caller headers', async () => {
		const fetchMock = stubFetch([jsonResponse({ ok: true })]);

		await csrfFetch('/api/v1/babies', {
			method: 'POST',
			headers: { 'Content-Type': 'application/json' }
		});

		const init = targetInits(fetchMock)[0]!;
		expect(init.headers).toEqual({
			'Content-Type': 'application/json',
			'X-CSRF-TOKEN': 'tok-1'
		});
		expect(init.method).toBe('POST');
	});

	it('retries once with a fresh token when the server rejects a stale one', async () => {
		const fetchMock = stubFetch([
			jsonResponse({ detail: ANTIFORGERY_FAILURE_DETAIL }, 400),
			jsonResponse({ ok: true })
		]);

		const res = await csrfFetch('/api/v1/babies', { method: 'POST' });

		expect(res.status).toBe(200);
		expect(targetInits(fetchMock)[1]!.headers).toMatchObject({ 'X-CSRF-TOKEN': 'tok-2' });
	});

	it('retries exactly once, surfacing a second rejection rather than looping', async () => {
		const fetchMock = stubFetch([
			jsonResponse({ detail: ANTIFORGERY_FAILURE_DETAIL }, 400),
			jsonResponse({ detail: ANTIFORGERY_FAILURE_DETAIL }, 400)
		]);

		const res = await csrfFetch('/api/v1/babies', { method: 'POST' });

		expect(res.status).toBe(400);
		expect(targetInits(fetchMock)).toHaveLength(2);
	});

	it('does not retry an ordinary validation 400', async () => {
		const fetchMock = stubFetch([jsonResponse({ errors: { Grams: ['Out of range.'] } }, 400)]);

		const res = await csrfFetch('/api/v1/babies', { method: 'POST' });

		expect(res.status).toBe(400);
		expect(targetInits(fetchMock)).toHaveLength(1);
	});

	it('leaves the response body readable after the antiforgery sniff', async () => {
		stubFetch([jsonResponse({ errors: { Grams: ['Out of range.'] } }, 400)]);

		const res = await csrfFetch('/api/v1/babies', { method: 'POST' });

		expect(await parseErrorMessage(res)).toBe('Out of range.');
	});
});

describe('getMe', () => {
	it('returns null when there is no session', async () => {
		vi.stubGlobal(
			'fetch',
			vi.fn(async () => new Response(null, { status: 401 }))
		);

		expect(await getMe()).toBeNull();
	});

	it('caches within the TTL, so a navigation costs no extra round trip', async () => {
		const fetchMock = vi.fn(async () => jsonResponse(me()));
		vi.stubGlobal('fetch', fetchMock);

		await getMe();
		await getMe();

		expect(fetchMock).toHaveBeenCalledTimes(1);
	});

	it('refetches once the TTL has passed', async () => {
		vi.useFakeTimers();
		const fetchMock = vi.fn(async () => jsonResponse(me()));
		vi.stubGlobal('fetch', fetchMock);

		await getMe();
		vi.advanceTimersByTime(ME_CACHE_TTL_MS + 1);
		await getMe();

		expect(fetchMock).toHaveBeenCalledTimes(2);
	});

	it('does not refetch just before the TTL expires', async () => {
		vi.useFakeTimers();
		const fetchMock = vi.fn(async () => jsonResponse(me()));
		vi.stubGlobal('fetch', fetchMock);

		await getMe();
		vi.advanceTimersByTime(ME_CACHE_TTL_MS - 1);
		await getMe();

		expect(fetchMock).toHaveBeenCalledTimes(1);
	});

	it('refetches immediately after invalidation rather than waiting out the TTL', async () => {
		const fetchMock = vi.fn(async () => jsonResponse(me()));
		vi.stubGlobal('fetch', fetchMock);

		await getMe();
		invalidateMeCache();
		await getMe();

		expect(fetchMock).toHaveBeenCalledTimes(2);
	});

	it('clears the cache when the fetch fails, so the next call retries', async () => {
		const fetchMock = vi
			.fn<() => Promise<Response>>()
			.mockRejectedValueOnce(new Error('offline'))
			.mockResolvedValueOnce(jsonResponse(me()));
		vi.stubGlobal('fetch', fetchMock);

		await expect(getMe()).rejects.toThrow('offline');
		expect(await getMe()).toMatchObject({ id: 'u1' });
	});

	it('throws the server message on an unexpected error status', async () => {
		vi.stubGlobal(
			'fetch',
			vi.fn(async (url: string) =>
				url === ME_URL ? jsonResponse({ title: 'Server error' }, 500) : jsonResponse({})
			)
		);

		await expect(getMe()).rejects.toThrow('Server error');
	});

	// The signed-in user's saved language is what they see — not `localStorage`, and not the
	// unauthenticated `sv` default. Each of these starts from the suite-wide `en` pin (see
	// `src/test-setup.ts`) and asserts where the locale lands after the response is parsed.
	describe('server language', () => {
		it('becomes the active locale', async () => {
			vi.stubGlobal(
				'fetch',
				vi.fn(async () => jsonResponse(me({ language: 'sv' })))
			);

			await getMe();

			expect(getLocale()).toBe('sv');
		});

		it('switches back to en for an account that stored en', async () => {
			setLocale('sv');
			vi.stubGlobal(
				'fetch',
				vi.fn(async () => jsonResponse(me({ language: 'en' })))
			);

			await getMe();

			expect(getLocale()).toBe('en');
		});

		it('leaves the locale alone for a code this build has no dictionary for', async () => {
			vi.stubGlobal(
				'fetch',
				vi.fn(async () => jsonResponse(me({ language: 'klingon' })))
			);

			await getMe();

			expect(getLocale()).toBe('en');
		});

		it('leaves the locale alone when there is no session', async () => {
			setLocale('sv');
			vi.stubGlobal(
				'fetch',
				vi.fn(async () => new Response(null, { status: 401 }))
			);

			await getMe();

			expect(getLocale()).toBe('sv');
		});
	});
});

describe('needsOnboarding', () => {
	it('is true until the user has set a name', () => {
		expect(needsOnboarding(me({ name: null }))).toBe(true);
		expect(needsOnboarding(me({ name: 'Ada' }))).toBe(false);
	});
});
