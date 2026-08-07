/**
 * IMPORTANT: Bump CACHE_NAME on every deploy so users receive the latest shell assets.
 * TODO: Automate cache versioning in CI/CD to avoid manual bumps.
 */
const CACHE_NAME = 'babytabs-shell-v2';
const CORE_URLS = ['/', '/index.html'];

/** Written at build time by `scripts/generate-precache-manifest.mjs`. */
const PRECACHE_MANIFEST_URL = '/precache-manifest.json';

/**
 * The build's own list of every route chunk, shared chunk and stylesheet.
 *
 * This is what lets a route the user has never opened still load with the server unreachable.
 * Scraping `index.html` (below) only ever finds the entry chunks, because SvelteKit reaches each
 * route through a dynamic import — so before this, going off-VPN and navigating anywhere new
 * failed hard.
 */
async function getManifestAssets() {
	const response = await fetch(PRECACHE_MANIFEST_URL, { cache: 'no-store' });
	if (!response.ok) {
		throw new Error(`precache manifest unavailable (${response.status})`);
	}
	const assets = await response.json();
	if (!Array.isArray(assets) || assets.length === 0) {
		throw new Error('precache manifest empty or malformed');
	}
	return assets;
}

/**
 * Fallback for when the manifest cannot be read — an older deploy that predates it, or a partial
 * rollout. Finds the shell and its entry chunks and nothing else.
 *
 * Be clear about what this does and does not buy: the worker still activates with the shell
 * cached, but it does *not* get the app booting offline. Verified — with the manifest 404ing and
 * the server stopped, both a previously visited route and a never-visited one render nothing,
 * because the worker only claims the page after that first load's asset requests have already
 * completed uncontrolled, leaving the runtime cache empty. This is exactly the pre-manifest
 * behavior, so it is a floor to degrade onto, not a working offline mode. The build fails rather
 * than emit an empty manifest (see `scripts/generate-precache-manifest.mjs`), so a real deploy
 * should never land here.
 */
async function getShellAssets() {
	const seen = new Set(CORE_URLS);

	for (const url of CORE_URLS) {
		try {
			const response = await fetch(url, { cache: 'no-store' });
			if (!response.ok) {
				continue;
			}

			const html = await response.text();
			const matches = html.matchAll(/(?:src|href)=["']([^"']+\.(?:js|css)(?:\?[^"']*)?)["']/gi);
			for (const [, assetPath] of matches) {
				try {
					const assetUrl = new URL(assetPath, self.location.origin);
					seen.add(assetUrl.pathname + assetUrl.search);
				} catch {
					// Ignore malformed URLs.
				}
			}
		} catch {
			// Ignore network errors during install.
		}
	}

	return [...seen];
}

async function getPrecacheUrls() {
	try {
		return await getManifestAssets();
	} catch {
		return getShellAssets();
	}
}

self.addEventListener('install', (event) => {
	event.waitUntil(
		(async () => {
			const cache = await caches.open(CACHE_NAME);
			// ~100 requests on a fresh install or a CACHE_NAME bump, since `cache.add` fetches each
			// asset itself and the cache is empty in both cases — there is nothing to skip. Cheap
			// over a LAN and it happens once per deploy, but it scales with the manifest, so weigh
			// it before adding anything bulky (source maps and non-boot assets are excluded for
			// this reason — see the generator script).
			const shellAssets = await getPrecacheUrls();
			await Promise.allSettled(
				shellAssets.map(async (asset) => {
					try {
						await cache.add(asset);
					} catch {
						// Ignore individual cache failures so install can continue.
					}
				})
			);
			await self.skipWaiting();
		})()
	);
});

self.addEventListener('activate', (event) => {
	event.waitUntil(
		(async () => {
			const keys = await caches.keys();
			await Promise.all(keys.filter((key) => key !== CACHE_NAME).map((key) => caches.delete(key)));
			await self.clients.claim();
		})()
	);
});

self.addEventListener('fetch', (event) => {
	const request = event.request;
	if (request.method !== 'GET') {
		return;
	}

	const url = new URL(request.url);
	if (url.origin !== self.location.origin) {
		return;
	}

	if (url.pathname.startsWith('/api/')) {
		event.respondWith(fetch(request));
		return;
	}

	event.respondWith(
		(async () => {
			if (request.mode === 'navigate') {
				try {
					const response = await fetch(request);
					if (response && response.status === 200 && response.type === 'basic') {
						const cache = await caches.open(CACHE_NAME);
						cache.put(request, response.clone());
					}
					return response;
				} catch {
					const fallback =
						(await caches.match(request)) ||
						(await caches.match('/')) ||
						(await caches.match('/index.html'));

					if (fallback) {
						return fallback;
					}

					return new Response('Offline', {
						status: 503,
						statusText: 'Service Unavailable'
					});
				}
			}

			const cached = await caches.match(request);
			if (cached) {
				return cached;
			}

			try {
				const response = await fetch(request);
				if (!response || response.status !== 200 || response.type !== 'basic') {
					return response;
				}

				const cache = await caches.open(CACHE_NAME);
				cache.put(request, response.clone());
				return response;
			} catch {
				return new Response('', {
					status: 503,
					statusText: 'Service Unavailable'
				});
			}
		})()
	);
});
