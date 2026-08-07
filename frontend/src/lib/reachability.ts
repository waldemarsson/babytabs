// Is *this* server reachable — deliberately not "is the browser online".
//
// `navigator.onLine` (and therefore `online.svelte.ts`) cannot answer this. BabyTabs is served
// from the household's own network and reached from outside it over a VPN: with the VPN down the
// phone has perfectly good internet, so `navigator.onLine` is `true` while every request to this
// origin fails. `online.svelte.ts` still answers its own question — whether the device has any
// connectivity, which is what the timer-disabling banner wants — and is left alone.

// Liveness, not readiness: `/health/live` runs a single in-process check with no auth and no
// database, so polling it during an outage costs the server nothing. `/health/ready` opens a DB
// connection and must not be used here.
const PROBE_URL = '/api/v1/health/live';

const INITIAL_PROBE_DELAY_MS = 1_000;
const PROBE_BACKOFF_FACTOR = 2;
const MAX_PROBE_DELAY_MS = 30_000;
// ~8 minutes of probing all told. Bounded because an unattended tab should eventually go quiet;
// the manual retry stays available forever, so giving up costs the user a tap, not a recovery.
const MAX_PROBE_ATTEMPTS = 20;

const AUTO_RELOAD_KEY = 'babytabs-auto-reload-at';
const AUTO_RELOAD_COUNT_KEY = 'babytabs-auto-reload-count';

/** How long after an automatic reload another one is refused. */
export const AUTO_RELOAD_GUARD_MS = 30_000;

/** Hard ceiling on automatic reloads per session, independent of the time window above.
 *
 *  The window alone only rate-limits a loop, it does not end one: a caller that keeps declining
 *  and re-succeeding would reload every `AUTO_RELOAD_GUARD_MS` forever. Both entry points now gate
 *  on a live probe before this screen is shown at all, so that should be unreachable — this is the
 *  backstop for when it is not. */
const MAX_AUTO_RELOADS = 3;

// Transport-level failures, per engine. There is no structured signal to test instead — a failed
// `fetch` and a failed dynamic import both surface as a bare `TypeError` whose message is the only
// thing distinguishing "the server said no" from "nothing answered" — so this list is matched by
// wording and will need extending as engines reword. It is a *hint* only: callers treat a live
// probe as the real answer (see `components/ErrorScreen.svelte`), so a missed wording costs a
// wrong first paint, never a wrong outcome.
const NETWORK_ERROR_PATTERNS = [
	'failed to fetch', // Chrome/Edge — fetch, and the prefix of its dynamic-import message
	'load failed', // Safari — fetch
	'networkerror when attempting to fetch resource', // Firefox — fetch
	'error loading dynamically imported module', // Firefox — dynamic import
	'importing a module script failed' // Safari — dynamic import
];

/** True when `error` is a transport-level failure — nothing answered — rather than an error the
 *  server produced. An HTTP error like `Request failed (500).` is *not* one: the server answered,
 *  so it is reachable and the user needs the detail, not a VPN hint. */
export function isNetworkError(error: unknown): boolean {
	const message = error instanceof Error ? error.message : typeof error === 'string' ? error : null;
	if (message === null) {
		return false;
	}
	const normalized = message.toLowerCase();
	return NETWORK_ERROR_PATTERNS.some((pattern) => normalized.includes(pattern));
}

/** One reachability check. Resolves `true` only if the server actually answered ok; never
 *  rejects, so callers can treat it as a plain boolean without a try/catch at every use site. */
export async function probeServer(): Promise<boolean> {
	try {
		// `no-store` so neither the HTTP cache nor the service worker can answer this from a
		// previous success — a cached 200 would report a dead server as healthy.
		const response = await fetch(PROBE_URL, { cache: 'no-store' });
		return response.ok;
	} catch {
		return false;
	}
}

/** Polls until the server answers, then calls `onReachable`. Returns a teardown.
 *
 *  `onReachable` returns whether it actually acted: `true` stops the loop, `false` keeps polling.
 *  The distinction matters because a caller can legitimately decline — `UnreachableScreen` refuses
 *  to auto-reload twice inside its guard window — and stopping there would mean no further
 *  automatic recovery ever, even once that window has passed.
 *
 *  Pauses entirely while the document is hidden and probes immediately when it becomes visible
 *  again: the case this exists for is a phone put away mid-outage and taken out once the VPN is
 *  back, where polling in between would be pure battery cost. */
export function watchReachability(onReachable: () => boolean): () => void {
	let timer: ReturnType<typeof setTimeout> | null = null;
	let delay = INITIAL_PROBE_DELAY_MS;
	let attempts = 0;
	let stopped = false;

	function schedule() {
		// Nothing scheduled while hidden — `onVisibilityChange` restarts the loop.
		if (stopped || document.hidden || attempts >= MAX_PROBE_ATTEMPTS) {
			return;
		}
		timer = setTimeout(run, delay);
		delay = Math.min(delay * PROBE_BACKOFF_FACTOR, MAX_PROBE_DELAY_MS);
	}

	async function run() {
		timer = null;
		if (stopped || document.hidden) {
			return;
		}
		attempts += 1;
		const reachable = await probeServer();
		if (stopped) {
			return;
		}
		if (reachable && onReachable()) {
			return;
		}
		// Either still down, or up but the caller passed on it — keep watching either way, on the
		// same backoff. Deliberately not reset to the minimum on a declined result: at 1s a caller
		// declining for ~30s would burn the whole attempt cap before its window expired, which is
		// the exact starvation this branch exists to avoid. Backing off normally puts a retry past
		// 30s around the seventh attempt, well inside the cap.
		schedule();
	}

	function onVisibilityChange() {
		if (stopped || document.hidden) {
			return;
		}
		// Coming back to the app is the strongest hint that something changed, so check now
		// rather than waiting out a backed-off delay the user never saw.
		if (timer !== null) {
			clearTimeout(timer);
			timer = null;
		}
		delay = INITIAL_PROBE_DELAY_MS;
		void run();
	}

	document.addEventListener('visibilitychange', onVisibilityChange);
	schedule();

	return () => {
		stopped = true;
		if (timer !== null) {
			clearTimeout(timer);
			timer = null;
		}
		document.removeEventListener('visibilitychange', onVisibilityChange);
	};
}

/** False if an automatic reload happened within `AUTO_RELOAD_GUARD_MS`, or if this session has
 *  already spent its `MAX_AUTO_RELOADS`.
 *
 *  Guards the case where the server is reachable but the app still errors: without it, every
 *  successful probe would trigger a reload that lands straight back on the error screen. The window
 *  paces that; the count ends it. The manual retry deliberately ignores both — a user asking again
 *  is not a loop. */
export function canAutoReload(): boolean {
	try {
		const count = Number(sessionStorage.getItem(AUTO_RELOAD_COUNT_KEY));
		if (Number.isFinite(count) && count >= MAX_AUTO_RELOADS) {
			return false;
		}
		const stored = Number(sessionStorage.getItem(AUTO_RELOAD_KEY));
		if (!Number.isFinite(stored) || stored === 0) {
			return true;
		}
		return Date.now() - stored > AUTO_RELOAD_GUARD_MS;
	} catch {
		// Storage denied (Safari private mode). Losing the guard is survivable; throwing from the
		// screen that exists to recover from a crash is not.
		return true;
	}
}

/** Records an automatic reload for `canAutoReload()` to see after the page comes back. */
export function markAutoReload(): void {
	try {
		const count = Number(sessionStorage.getItem(AUTO_RELOAD_COUNT_KEY));
		sessionStorage.setItem(AUTO_RELOAD_COUNT_KEY, String((Number.isFinite(count) ? count : 0) + 1));
		sessionStorage.setItem(AUTO_RELOAD_KEY, String(Date.now()));
	} catch {
		// Same as above — best effort.
	}
}
