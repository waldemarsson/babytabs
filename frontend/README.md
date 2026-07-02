# BabyTabs frontend

SvelteKit app (Svelte 5, runes mode) built as a static SPA and served by the .NET backend —
see [`../docs/architecture.md`](../docs/architecture.md) for the full runtime picture.

## Build output

`@sveltejs/adapter-static` is configured (`vite.config.ts`) to emit the SPA build straight into
`../backend/BabyTabs.Api/wwwroot` with `index.html` as the SPA fallback — no separate copy step.
That folder is gitignored; a fresh clone has nothing there until you build.

```sh
npm install
npm run build   # emits static SPA into backend/BabyTabs.Api/wwwroot
```

## Developing

```sh
npm run dev
```

`npm run dev` proxies `/api/*` requests to the .NET backend at `http://localhost:5039` (see the
`server.proxy` block in `vite.config.ts` and the backend's `Properties/launchSettings.json`), so
run the backend alongside the dev server to exercise API calls.

## Checks

```sh
npm run check   # svelte-kit sync + svelte-check
```

See the root [`README.md`](../README.md) for the full local-dev flow (Docker Compose) and
deploy pipeline.
