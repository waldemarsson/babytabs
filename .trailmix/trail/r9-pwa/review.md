---
slug: r9-pwa
waypoint: review
status: approved
updated: 2026-07-05
---

Strengths: `sw.js:59-71` correctly leaves cross-origin (Google Fonts) requests to the browser and routes `/api/**` network-only before touching cache — API isolation is clean; `sw.js:44-51` deletes stale caches on activate (beyond spec); `sw.js:39,50` `skipWaiting()`+`clients.claim()` present; manifest.json matches spec exactly; `npm run check/lint/format:check` all green and `npm run build` emits `manifest.json`, `/sw.js`, `apple-touch-icon` + module js/css refs into `wwwroot/index.html` (SW asset parser will pick these up).

HIGH: none

MEDIUM:
- M1 · frontend/static/sw.js:35 · `cache.addAll(shellAssets)` is atomic and the `try/catch` only wraps the HTML fetch, not `addAll` → if any single parsed asset 404s/fails, the whole install rejects and the SW never activates (no offline, unreliable install) → cache assets individually (loop `cache.add` with per-asset try/catch, or `Promise.allSettled`) so one bad URL can't abort install.
- M2 · frontend/static/sw.js:71-93 · navigation requests are plain cache-first with no shell fallback → offline refresh/deep-link on `/login` or `/onboarding` (cache miss + network fail) yields a browser error instead of the cached SPA shell → for `request.mode === 'navigate'`, fall back to cached `/` (or `/index.html`) on miss/network failure. (AC4 still passes for `/`, but the offline promise is narrower than "installed app works offline".)
- M3 · frontend/static/sw.js:1 · cache-first on `index.html` means new deploys are not served until `CACHE_NAME` is manually bumped; nothing automates the version bump, so a deploy that doesn't change `sw.js` leaves users on the stale shell indefinitely → automate cache-version stamping in build/CI, or use stale-while-revalidate for the HTML shell. (Flagged as an accepted MVP tradeoff in plan risks.)

LOW:
- L1 · frontend/static/icons/icon-512-maskable.png · byte-identical to icon-512.png (same md5) → no maskable safe-zone padding, so Android adaptive masking may clip logo edges → generate a padded maskable variant later (documented MVP tradeoff).
- L2 · frontend/src/app.html:20-24 · `navigator.serviceWorker.register('/sw.js')` has no `.catch` → registration failures are silent → add a `.catch(console.error)` for diagnosability.
- L3 · frontend/static/sw.js:76-91 · offline cache-miss for a cacheable asset throws an unhandled fetch rejection (no fallback) → acceptable for MVP but a graceful fallback would harden the offline path.

Spec compliance:
- [x] AC1 — install prompt: valid manifest, linked in `<head>`, SW registered with fetch handler
- [x] AC2 — `display: standalone` in manifest.json
- [x] AC3 — Lighthouse installability: 192+512 PNG icons, name/short_name, start_url, standalone, registered SW all present
- [~] AC4 — app shell offline holds for `/` (precached), but subroute offline refresh fails (see M2)
- [x] AC5 — `/api/**` is network-only, bypasses cache entirely (sw.js:66-69)
- [x] AC6 — `check`, `lint`, `format:check` all green (verified locally)

Verdict: With fixes — installability and all spec ACs are met and code is clean; M1 (fragile atomic install) and M2 (no navigation shell fallback) should be addressed to make the offline story robust, but neither blocks the PWA becoming installable.
