import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { invalidateAntiforgeryToken } from '#lib/auth.js';
import {
	logVitaminD,
	logVitaminDWithRecovery,
	VitaminDAlreadyLoggedError
} from '#lib/vitamin-d.js';

const ANTIFORGERY_URL = '/api/v1/auth/antiforgery';
const TARGET_URL = '/api/v1/babies/b1/vitamin-d';

function jsonResponse(body: unknown, status = 200): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: { 'Content-Type': 'application/json' }
	});
}

/** Serves fresh antiforgery tokens, and returns the queued responses for the target URL — same
 *  shape as auth.test.ts's `csrfFetch` stub. */
function stubFetch(targetResponses: Response[]) {
	let issued = 0;
	const fetchMock = vi.fn<(url: string, init?: RequestInit) => Promise<Response>>(async (url) => {
		if (url === ANTIFORGERY_URL) {
			return jsonResponse({ token: `tok-${++issued}` });
		}
		return targetResponses.shift() ?? jsonResponse({ unexpected: true }, 500);
	});
	vi.stubGlobal('fetch', fetchMock);
	return fetchMock;
}

function targetCall(fetchMock: ReturnType<typeof stubFetch>) {
	const call = fetchMock.mock.calls.find(([url]) => url !== ANTIFORGERY_URL);
	if (!call) throw new Error('vitamin-d endpoint was never called');
	return { url: call[0], init: call[1] ?? {} };
}

beforeEach(() => {
	invalidateAntiforgeryToken();
});

afterEach(() => {
	vi.unstubAllGlobals();
});

describe('logVitaminD', () => {
	it('posts to the vitamin-d route with the CSRF token attached, no body', async () => {
		const fetchMock = stubFetch([
			jsonResponse({
				id: 'e1',
				type: 'vitaminD',
				startTime: '2026-07-30T08:00:00Z',
				endTime: '2026-07-30T08:00:00Z',
				notes: null,
				detail: { kind: 'vitaminD', drops: 5 },
				loggedByName: 'Ada'
			})
		]);

		const result = await logVitaminD('b1');

		const { url, init } = targetCall(fetchMock);
		expect(url).toBe(TARGET_URL);
		expect(init.method).toBe('POST');
		expect(init.body).toBeUndefined();
		expect(init.headers).toMatchObject({ 'X-CSRF-TOKEN': 'tok-1' });
		expect(result).toMatchObject({ type: 'vitaminD', detail: { kind: 'vitaminD', drops: 5 } });
	});

	it('throws the typed conflict error on a 409, carrying the server message', async () => {
		stubFetch([jsonResponse({ title: 'A vitamin D dose has already been logged.' }, 409)]);

		const error = await logVitaminD('b1').catch((e: unknown) => e);

		expect(error).toBeInstanceOf(VitaminDAlreadyLoggedError);
		expect((error as Error).message).toBe('A vitamin D dose has already been logged.');
	});

	it('throws an ordinary error carrying the parsed message for any other failure', async () => {
		stubFetch([jsonResponse({ title: 'Baby not found' }, 404)]);

		const error = await logVitaminD('b1').catch((e: unknown) => e);

		expect(error).not.toBeInstanceOf(VitaminDAlreadyLoggedError);
		expect(error).toBeInstanceOf(Error);
		expect((error as Error).message).toBe('Baby not found');
	});

	it('reports the status when a non-409 failure body carries no recognizable shape', async () => {
		stubFetch([jsonResponse({ unexpected: true }, 500)]);

		await expect(logVitaminD('b1')).rejects.toThrow('Request failed (500).');
	});
});

describe('logVitaminDWithRecovery', () => {
	it('posts, refreshes, and reports no error on success', async () => {
		const post = vi.fn().mockResolvedValue(undefined);
		const refresh = vi.fn().mockResolvedValue(undefined);

		const error = await logVitaminDWithRecovery(post, refresh);

		expect(error).toBe('');
		expect(post).toHaveBeenCalledOnce();
		expect(refresh).toHaveBeenCalledOnce();
	});

	it('refreshes to the taken state instead of surfacing a conflict, on a 409', async () => {
		const post = vi.fn().mockRejectedValue(new VitaminDAlreadyLoggedError('already logged'));
		const refresh = vi.fn().mockResolvedValue(undefined);

		const error = await logVitaminDWithRecovery(post, refresh);

		expect(error).toBe('');
		expect(refresh).toHaveBeenCalledOnce();
	});

	// The bug this guards: a 409 followed by a failing refresh used to be swallowed
	// (`.catch(() => {})`), leaving the strip untaken and tappable with no error on screen.
	it('surfaces the refresh failure, rather than discarding it, when the post-conflict refresh fails', async () => {
		const post = vi.fn().mockRejectedValue(new VitaminDAlreadyLoggedError('already logged'));
		const refresh = vi.fn().mockRejectedValue(new Error('offline'));

		const error = await logVitaminDWithRecovery(post, refresh);

		expect(error).toBe('offline');
	});

	it('reports an ordinary post failure without attempting a refresh', async () => {
		const post = vi.fn().mockRejectedValue(new Error('Baby not found'));
		const refresh = vi.fn().mockResolvedValue(undefined);

		const error = await logVitaminDWithRecovery(post, refresh);

		expect(error).toBe('Baby not found');
		expect(refresh).not.toHaveBeenCalled();
	});

	it('propagates a failure from the success-path refresh too', async () => {
		const post = vi.fn().mockResolvedValue(undefined);
		const refresh = vi.fn().mockRejectedValue(new Error('offline'));

		const error = await logVitaminDWithRecovery(post, refresh);

		expect(error).toBe('offline');
	});
});
