---
slug: r9-pwa
waypoint: plan
status: approved
updated: 2026-07-05
---

# Plan: R9 — PWA (manifest, service worker, install, icons)

**Goal:** Make BabyTabs installable as a PWA with a manifest, resized icons, and an app-shell service worker — no new runtime dependencies.

**Architecture:** Add `manifest.json` and `sw.js` to `frontend/static/` (copied verbatim to `wwwroot` at build time). Register the SW via an inline script in `app.html`. Use `sips` (macOS built-in) to downscale the existing 1024×1024 `icon.png` to the required sizes — no build-time image processing needed. SW uses cache-first for the app shell and network-only for `/api/**`.

## Global constraints
- `theme-color` stays `#15171a` throughout
- Static files go in `frontend/static/` only — never hand-edit `backend/BabyTabs.Api/wwwroot`
- No new runtime dependencies; dev tooling only if needed
- `npm run check`, `npm run lint`, `npm run format:check` must pass

## File structure
- `frontend/static/manifest.json` — Create — Web App Manifest
- `frontend/static/icons/icon-192.png` — Create — 192×192 icon (resized from `icon.png`)
- `frontend/static/icons/icon-512.png` — Create — 512×512 icon (resized from `icon.png`)
- `frontend/static/icons/icon-512-maskable.png` — Create — 512×512 maskable icon (same source; `purpose: maskable`)
- `frontend/static/sw.js` — Create — app-shell service worker
- `frontend/src/app.html` — Modify — add `<link rel="manifest">`, `<link rel="apple-touch-icon">`, inline SW registration script

## Public contracts (keep stable across tasks)
- `manifest.json` — `icons` array references `/icons/icon-192.png` (purpose: any), `/icons/icon-512.png` (purpose: any), `/icons/icon-512-maskable.png` (purpose: maskable)
- `sw.js` — cache name `babytabs-shell-v1`; precaches `["/", "/index.html"]` plus all `.js`/`.css` assets fetched during install; routes `/api/**` as network-only, everything else cache-first

## Tasks

### T1: Icons
**Files:** Create — `frontend/static/icons/icon-192.png`, `icon-512.png`, `icon-512-maskable.png`
**Deliverable:** Three correctly sized PNGs in `frontend/static/icons/` derived from the existing `icon.png` via `sips -z <h> <w>`.
**Contract:** Paths and sizes match the `manifest.json` `icons` array exactly.
**Behaviors to cover with tests:** n/a (static assets — verified visually and by Lighthouse)
**Gate:** `ls -lh frontend/static/icons/` shows three files; each opens correctly at its stated size.

### T2: Web App Manifest
**Files:** Create — `frontend/static/manifest.json`
**Deliverable:** Valid manifest with `name: "BabyTabs"`, `short_name: "BabyTabs"`, `display: "standalone"`, `start_url: "/"`, `background_color: "#15171a"`, `theme_color: "#15171a"`, and the three icon entries from T1.
**Contract:** `/manifest.json` is reachable at the deployed URL root; icon `src` paths are relative to the manifest (i.e. `/icons/icon-*.png`).
**Behaviors to cover with tests:** n/a (static file — validated by Lighthouse)
**Gate:** `cat frontend/static/manifest.json` parses as valid JSON; `jq '.icons | length'` returns 3.

### T3: HTML wiring
**Files:** Modify — `frontend/src/app.html`
**Deliverable:** Add `<link rel="manifest" href="/manifest.json">` and `<link rel="apple-touch-icon" href="/icons/icon-192.png">` in `<head>`. Add inline SW registration script before `%sveltekit.head%` that calls `navigator.serviceWorker.register('/sw.js')` guarded by feature detection.
**Contract:** SW registration fires on every page load; manifest link is present in the document `<head>`.
**Behaviors to cover with tests:** n/a (markup — verified by Lighthouse and manual browser inspection)
**Gate:** `npm run build` succeeds; `backend/BabyTabs.Api/wwwroot/index.html` contains `manifest.json` and `sw.js` references.

### T4: Service worker
**Files:** Create — `frontend/static/sw.js`
**Deliverable:** SW that on `install` precaches `/` and all JS/CSS assets; on `fetch` returns cache-first for same-origin non-API requests and network-only for `/api/**`. Cache name `babytabs-shell-v1`. Calls `skipWaiting()` + `clients.claim()` so updates take effect immediately.
**Contract:** Cache name `babytabs-shell-v1` (bump version to bust cache on redeploy). API routes bypass the SW entirely. `sw.js` must be at `frontend/static/sw.js` so it is served from `/sw.js` (SW scope = `/`).
**Behaviors to cover with tests:**
- App shell (`/`) loads from cache when offline (after first visit)
- `/api/**` requests pass through to network unmodified
- A new SW version activates immediately without manual reload
**Gate:** Chrome DevTools → Application → Service Workers shows SW registered and active; Network tab shows cached asset hits after offline toggle; Lighthouse PWA audit installability checks all pass.

## Tests
- AC: Install prompt appears → T2 (valid manifest) + T3 (manifest linked) + T4 (SW registered)
- AC: Standalone mode → T2 (`display: standalone`)
- AC: Lighthouse installability → T1 + T2 + T3 + T4
- AC: App shell offline → T4 (cache-first strategy)
- AC: API not intercepted → T4 (network-only for `/api/**`)
- AC: `npm run check/lint/format:check` green → T3 (only HTML change; no TS/Svelte files touched)

## Risks / trade-offs
- `sips` is macOS-only; if the project ever moves to Linux CI for icon generation, swap for `sharp` or `convert` (ImageMagick). Acceptable for MVP.
- Maskable icon uses the same source as the regular icon — if the icon has important content near the edges it may be clipped by the OS safe-zone. Acceptable for MVP; a dedicated maskable asset can replace it later.
- SW cache-busting relies on renaming the cache (`babytabs-shell-v1` → `v2` etc.) on redeploy. For MVP this is manual; a future R12/CI step could automate it.

## Open questions
- None
