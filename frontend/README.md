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
npm test        # Vitest unit suite (run once)
```

CI runs `lint`, `format:check`, `check`, `test`, and `build` on every PR.

## Tests

Vitest, configured in the `test` block of `vite.config.ts`. Unit tests only, colocated with the
modules they cover (`src/lib/format.ts` → `src/lib/format.test.ts`) and scoped to the
framework-free logic in `src/lib/` — there is no component-test or E2E layer.

```sh
npm test             # run once
npm run test:watch   # watch mode
npm run test:coverage  # local coverage report, no threshold, not run in CI
```

Conventions (test placement, the pinned time zone, resetting module-level caches, what is
deliberately left untested) are documented in
[`../.github/instructions/references/frontend/05-code-quality.md`](../.github/instructions/references/frontend/05-code-quality.md).

See the root [`README.md`](../README.md) for the full local-dev flow (Docker Compose) and
deploy pipeline.
