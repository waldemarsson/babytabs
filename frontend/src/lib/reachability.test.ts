import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
	AUTO_RELOAD_GUARD_MS,
	canAutoReload,
	isNetworkError,
	markAutoReload,
	probeServer,
	watchReachability
} from '#lib/reachability.js';

describe('isNetworkError', () => {
	// One case per engine, because the only signal a browser gives for a transport-level failure
	// is the message text and no two engines word it the same. These strings are the contract.
	it.each([
		['Chrome fetch', 'Failed to fetch'],
		['Safari fetch', 'Load failed'],
		['Firefox fetch', 'NetworkError when attempting to fetch resource.'],
		['Chrome import', 'Failed to fetch dynamically imported module: https://host/_app/x.js'],
		['Firefox import', 'error loading dynamically imported module'],
		['Safari import', 'Importing a module script failed.']
	])('is true for a %s failure', (_engine, message) => {
		expect(isNetworkError(new TypeError(message))).toBe(true);
	});

	it('is case-insensitive, since engines disagree on capitalisation', () => {
		expect(isNetworkError(new TypeError('failed to fetch'))).toBe(true);
	});

	it('is true for a bare string carrying the same wording', () => {
		expect(isNetworkError('Failed to fetch')).toBe(true);
	});

	it('is false for an ordinary application error', () => {
		expect(isNetworkError(new Error('Baby not found'))).toBe(false);
	});

	// The distinction that matters: the server answered, so it is reachable. A 500 must reach the
	// generic branch and keep its detail, not be laundered into "check your VPN".
	it('is false for an HTTP-level failure, which means the server did answer', () => {
		expect(isNetworkError(new Error('Request failed (500).'))).toBe(false);
	});

	it.each([
		['null', null],
		['undefined', undefined],
		['a number', 42],
		['a plain object', { message: 'Failed to fetch' }]
	])('is false for %s', (_label, value) => {
		expect(isNetworkError(value)).toBe(false);
	});
});

describe('probeServer', () => {
	afterEach(() => {
		vi.unstubAllGlobals();
	});

	it('probes the liveness endpoint, which needs neither auth nor the database', async () => {
		const fetchMock = vi.fn(async () => new Response('Healthy', { status: 200 }));
		vi.stubGlobal('fetch', fetchMock);

		await probeServer();

		expect(fetchMock).toHaveBeenCalledWith(
			'/api/v1/health/live',
			expect.objectContaining({ cache: 'no-store' })
		);
	});

	it('is true when the server answers ok', async () => {
		vi.stubGlobal('fetch', async () => new Response('Healthy', { status: 200 }));
		await expect(probeServer()).resolves.toBe(true);
	});

	it('is false when the server answers but is not ok', async () => {
		vi.stubGlobal('fetch', async () => new Response('', { status: 503 }));
		await expect(probeServer()).resolves.toBe(false);
	});

	it('is false, not rejected, when the request never reaches the server', async () => {
		vi.stubGlobal('fetch', async () => {
			throw new TypeError('Failed to fetch');
		});
		await expect(probeServer()).resolves.toBe(false);
	});
});

describe('watchReachability', () => {
	let hidden = false;
	let listeners: Array<() => void>;

	beforeEach(() => {
		vi.useFakeTimers();
		hidden = false;
		listeners = [];
		vi.stubGlobal('document', {
			get hidden() {
				return hidden;
			},
			addEventListener: (_type: string, handler: () => void) => listeners.push(handler),
			removeEventListener: (_type: string, handler: () => void) => {
				listeners = listeners.filter((registered) => registered !== handler);
			}
		});
	});

	afterEach(() => {
		vi.useRealTimers();
		vi.unstubAllGlobals();
	});

	function stubProbe(results: boolean[]) {
		const fetchMock = vi.fn(async () => {
			const ok = results.shift() ?? false;
			return new Response('', { status: ok ? 200 : 503 });
		});
		vi.stubGlobal('fetch', fetchMock);
		return fetchMock;
	}

	it('does not probe before the first interval elapses', async () => {
		const fetchMock = stubProbe([]);
		const stop = watchReachability(vi.fn(() => true));

		expect(fetchMock).not.toHaveBeenCalled();
		stop();
	});

	it('calls back once the server answers', async () => {
		stubProbe([false, true]);
		const onReachable = vi.fn(() => true);
		const stop = watchReachability(onReachable);

		await vi.advanceTimersByTimeAsync(30_000);

		expect(onReachable).toHaveBeenCalledTimes(1);
		stop();
	});

	it('stops probing after the first success, so the callback fires once', async () => {
		stubProbe([true, true, true]);
		const onReachable = vi.fn(() => true);
		const stop = watchReachability(onReachable);

		await vi.advanceTimersByTimeAsync(30_000);

		expect(onReachable).toHaveBeenCalledTimes(1);
		stop();
	});

	// A caller may legitimately pass on a reachable server — `UnreachableScreen` refuses to
	// auto-reload twice inside its guard window. Stopping there would mean no automatic recovery
	// ever again, even once that window expired.
	it('keeps watching when the caller declines to act on a reachable server', async () => {
		stubProbe([true, true, true, true, true, true, true, true]);
		const onReachable = vi.fn(() => false);
		const stop = watchReachability(onReachable);

		await vi.advanceTimersByTimeAsync(120_000);

		expect(onReachable.mock.calls.length).toBeGreaterThan(1);
		stop();
	});

	// The declined path must not spin at the minimum delay either — that would burn the attempt
	// cap long before a ~30s guard window expired.
	it('offers the declining caller a retry past 30s while still under the attempt cap', async () => {
		stubProbe(Array(20).fill(true));
		const onReachable = vi.fn(() => false);
		const stop = watchReachability(onReachable);

		await vi.advanceTimersByTimeAsync(30_000);
		const beforeWindowClosed = onReachable.mock.calls.length;
		await vi.advanceTimersByTimeAsync(60_000);

		expect(onReachable.mock.calls.length).toBeGreaterThan(beforeWindowClosed);
		stop();
	});

	it('backs off, so a long outage does not hammer the endpoint', async () => {
		const fetchMock = stubProbe([]);
		const stop = watchReachability(vi.fn(() => true));

		await vi.advanceTimersByTimeAsync(10_000);
		const early = fetchMock.mock.calls.length;
		await vi.advanceTimersByTimeAsync(10_000);
		const late = fetchMock.mock.calls.length - early;

		expect(late).toBeLessThan(early);
		stop();
	});

	it('gives up rather than probing forever', async () => {
		const fetchMock = stubProbe([]);
		const stop = watchReachability(vi.fn(() => true));

		await vi.advanceTimersByTimeAsync(60 * 60 * 1000);
		const settled = fetchMock.mock.calls.length;
		await vi.advanceTimersByTimeAsync(60 * 60 * 1000);

		expect(fetchMock.mock.calls.length).toBe(settled);
		stop();
	});

	// The phone-in-a-pocket case: a backgrounded tab must not keep waking up to poll.
	it('does not probe while the document is hidden', async () => {
		const fetchMock = stubProbe([]);
		hidden = true;
		const stop = watchReachability(vi.fn(() => true));

		await vi.advanceTimersByTimeAsync(30_000);

		expect(fetchMock).not.toHaveBeenCalled();
		stop();
	});

	it('probes immediately when the document becomes visible again', async () => {
		stubProbe([true]);
		hidden = true;
		const onReachable = vi.fn(() => true);
		const stop = watchReachability(onReachable);

		hidden = false;
		listeners.forEach((notify) => notify());
		await vi.advanceTimersByTimeAsync(0);

		expect(onReachable).toHaveBeenCalledTimes(1);
		stop();
	});

	it('stops probing and unregisters its listener once torn down', async () => {
		const fetchMock = stubProbe([]);
		const stop = watchReachability(vi.fn(() => true));

		stop();
		await vi.advanceTimersByTimeAsync(60_000);

		expect(fetchMock).not.toHaveBeenCalled();
		expect(listeners).toHaveLength(0);
	});
});

describe('auto-reload loop guard', () => {
	beforeEach(() => {
		vi.useFakeTimers();
		const store = new Map<string, string>();
		vi.stubGlobal('sessionStorage', {
			getItem: (key: string) => store.get(key) ?? null,
			setItem: (key: string, value: string) => store.set(key, value),
			removeItem: (key: string) => store.delete(key)
		});
	});

	afterEach(() => {
		vi.useRealTimers();
		vi.unstubAllGlobals();
	});

	it('allows the first auto-reload', () => {
		expect(canAutoReload()).toBe(true);
	});

	// Without this, an error that survives the reload reloads again the moment the probe
	// succeeds — a server that is up but broken would spin forever.
	it('refuses a second auto-reload inside the guard window', () => {
		markAutoReload();
		expect(canAutoReload()).toBe(false);
	});

	it('allows another auto-reload once the guard window has passed', () => {
		markAutoReload();
		vi.advanceTimersByTime(AUTO_RELOAD_GUARD_MS + 1);
		expect(canAutoReload()).toBe(true);
	});

	// The time window rate-limits a reload loop but never ends one. This does.
	it('stops allowing auto-reloads once the per-session ceiling is reached', () => {
		for (let i = 0; i < 3; i += 1) {
			markAutoReload();
			vi.advanceTimersByTime(AUTO_RELOAD_GUARD_MS + 1);
		}

		expect(canAutoReload()).toBe(false);
	});

	it('still allows reloads below the ceiling once the window has passed', () => {
		markAutoReload();
		vi.advanceTimersByTime(AUTO_RELOAD_GUARD_MS + 1);

		expect(canAutoReload()).toBe(true);
	});

	it('ignores a stored value it cannot parse', () => {
		sessionStorage.setItem('babytabs-auto-reload-at', 'not-a-number');
		expect(canAutoReload()).toBe(true);
	});

	// Safari in private mode throws on sessionStorage access. Losing the guard is survivable;
	// crashing the error screen that exists to recover from a crash is not.
	it('stays usable when sessionStorage throws', () => {
		vi.stubGlobal('sessionStorage', {
			getItem: () => {
				throw new Error('denied');
			},
			setItem: () => {
				throw new Error('denied');
			}
		});

		expect(() => markAutoReload()).not.toThrow();
		expect(canAutoReload()).toBe(true);
	});
});
