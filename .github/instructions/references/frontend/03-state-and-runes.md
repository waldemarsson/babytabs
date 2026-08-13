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
files) — see `src/lib/i18n/state.svelte.ts`. Pattern:

- Export a single `$state<T>(...)` object as the source of truth.
- Export plain functions that mutate fields on that object directly (Svelte's proxy makes this
  reactive) — don't return new objects and expect callers to reassign.
- Export derived-read helpers (e.g. `hasCompletedOnboarding()`, `getActiveBaby()`) as functions
  rather than exported `$derived` values, since `$derived` can only be declared inside component
  or `.svelte.ts` module scope tied to an effect root — plain functions are simpler for consumers.
- If the module needs to survive a page refresh, persist to `localStorage` behind a
  `typeof localStorage !== 'undefined'` guard (SSR-safety, even though this app is client-only) —
  see `persist()`/`loadInitial()` in `state.svelte.ts`.

Not every screen needs a shared module, though: `today-view-model.ts` is a plain (non-`.svelte.ts`)
module exporting a pure `buildTodayViewModel()` transform — the `$state` it feeds lives page-local
in `src/routes/+page.svelte`, rebuilt fresh from each `getToday`/`getEvents` response, since nothing
else reads or mutates it. Reach for a shared `.svelte.ts` module only when the state is genuinely
cross-component (like the active locale).

## Effects

Use `$effect` for side effects tied to component lifecycle (auth-gate redirects, intervals,
polling watchers) and always return a cleanup function when you register a timer/interval — see
`src/routes/+page.svelte`'s `setInterval` effect and `UnreachableScreen.svelte`'s reachability
watcher.

**Don't register `window`/`document` listeners from inside an `$effect`.** Declare them instead:
`<svelte:window onpageshow={...} />`, `<svelte:document onvisibilitychange={...} />`, and
`<svelte:window bind:online={get, set} />` for connectivity — Svelte owns registration and
teardown, so there is no cleanup function to forget. The root layout and Today both use this
shape.

The one exception is a listener that needs options `<svelte:*>` cannot express: `PullToRefresh.svelte`
registers its touch listeners with `{ passive: false }` because `preventDefault()` has no effect on
a passive listener. Take the exception only for a reason of that kind, and say so in a comment.
