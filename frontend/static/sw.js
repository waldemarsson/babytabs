/**
 * IMPORTANT: Bump CACHE_NAME on every deploy so users receive the latest shell assets.
 * TODO: Automate cache versioning in CI/CD to avoid manual bumps.
 */
const CACHE_NAME = 'babytabs-shell-v1';
const CORE_URLS = ['/', '/index.html'];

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

self.addEventListener('install', (event) => {
	event.waitUntil(
		(async () => {
			const cache = await caches.open(CACHE_NAME);
			const shellAssets = await getShellAssets();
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
