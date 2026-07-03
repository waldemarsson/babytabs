# State & Runes

`vite.config.ts` forces runes mode project-wide (`compilerOptions.runes` is `true` for every file
outside `node_modules`). This means:

- **Never** use `export let` for props, or the legacy `$:` reactive-statement syntax — use
  `$props()`, `$state()`, `$derived()` / `$derived.by()`, and `$effect()`.
- **Never** import from `svelte/store` (`writable`, `readable`, `derived`) for component or
  cross-component state — use `$state` in a `.svelte.ts` module instead (see below). Stores are
  legacy Svelte 4 API and have no place in this codebase.

## Shared state modules

Cross-component state lives in `.svelte.ts` files (only these can use runes outside `.svelte`
files) — see `src/lib/mock/state.svelte.ts`. Pattern:

- Export a single `$state<T>(...)` object as the source of truth.
- Export plain functions that mutate fields on that object directly (Svelte's proxy makes this
  reactive) — don't return new objects and expect callers to reassign.
- Export derived-read helpers (e.g. `hasCompletedOnboarding()`, `getActiveBaby()`) as functions
  rather than exported `$derived` values, since `$derived` can only be declared inside component
  or `.svelte.ts` module scope tied to an effect root — plain functions are simpler for consumers.
- If the module needs to survive a page refresh, persist to `localStorage` behind a
  `typeof localStorage !== 'undefined'` guard (SSR-safety, even though this app is client-only) —
  see `persist()`/`loadInitial()` in `state.svelte.ts`.

`src/lib/mock/state.svelte.ts` is a **temporary stand-in** for backend endpoints that don't exist
yet (see `docs/foundation-roadmap.md`). It's deliberately shaped to match the real API's eventual
response shape so swapping it for real `fetch` calls is a contained change — preserve that shape
when extending it, and don't scatter mock-only logic into components.

## Effects

Use `$effect` for side effects tied to component lifecycle (auth-gate redirects, event listeners,
intervals) and always return a cleanup function when you register a listener/timer/interval — see
`src/routes/+page.svelte`'s `online`/`offline` listener effect and its `setInterval` effect.
