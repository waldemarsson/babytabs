---
slug: r9-pwa
title: R9 — PWA (manifest, service worker, install, icons)
created: 2026-07-05
updated: 2026-07-05
waypoint: discuss
status: approved
document: done
---

# R9 — PWA (manifest, service worker, install, icons) — spec

**Problem / why:** BabyTabs is described as a mobile-first PWA but is currently not installable. There's no manifest, no service worker, and only a single unsized icon. Users can't add it to their home screen.

**In scope:**
- `frontend/static/manifest.json` — name, short_name, icons, theme_color (`#15171a`), background_color (`#15171a`), display: `standalone`, start_url: `/`
- Icon set: 192×192 and 512×512 PNG variants + maskable 512×512, generated from the existing `frontend/static/icon.png`
- `<link rel="manifest">` and `<link rel="apple-touch-icon">` added to `frontend/src/app.html`
- Minimal service worker: app-shell caching only (cache `index.html` + static assets so the shell loads offline; no data sync)
- Service worker registered in `frontend/src/app.html` or root layout
- Lighthouse PWA installability checks pass on the deployed site

**Out of scope:**
- Offline data sync (mvp.md §17.2 explicitly excludes this)
- Offline timer actions (mvp.md §12.3 — show "You're offline" banner instead)
- Light theme / theme toggle (R10)
- Push notifications
- Background sync

**Chosen approach:** Manual approach — write `manifest.json`, resize icons via sharp/ImageMagick script or use a browser-based generator, write a minimal `sw.js` that caches the app shell, and register it in `app.html`. No new Vite plugin dependency — keeps the build simple and the service worker transparent. SW strategy: cache-first for static assets, network-first for API calls (so `/api/**` always goes to the server).

**Constraints:**
- `theme-color` is already `#15171a` in `app.html` — keep consistent in manifest
- Static adapter outputs to `../backend/BabyTabs.Api/wwwroot` — service worker and manifest must be in `frontend/static/` so they're copied there at build time
- Service worker must be at root scope (`/sw.js`) to cover the whole app
- No new runtime dependencies; a dev-only `sharp` or equivalent for icon generation is acceptable

**Acceptance criteria:**
- [ ] Chrome/Edge "Install app" prompt appears on the deployed site
- [ ] Installed app opens in standalone mode (no browser chrome)
- [ ] Lighthouse PWA installability checks all pass
- [ ] App shell (Today screen) renders after install even with network off (static cache)
- [ ] `/api/**` requests fail gracefully offline (no SW interference — network-only)
- [ ] `npm run check`, `npm run lint`, `npm run format:check` green

**Edge cases:**
- Existing `icon.png` may not be square or high-res enough — confirm size before generating variants; if too small, note that a new source asset is needed
- iOS doesn't use `manifest.json` for home-screen icons — `<link rel="apple-touch-icon">` in `app.html` covers that
- SW update flow: new deploys should invalidate old cache — use a versioned cache name or `skipWaiting` + `clients.claim` so users don't get stale shell

**Affected areas (current code):**
- `frontend/src/app.html` — add manifest link, apple-touch-icon, SW registration script
- `frontend/static/` — add `manifest.json`, `sw.js`, icon variants
- `frontend/src/routes/+layout.svelte` — favicon link already there; may move or supplement

**Open questions:**
- Preferred icon generation method: script (sharp) or manual export / browser tool? (`icon.png` is 1024×1024 RGBA so either works.)
