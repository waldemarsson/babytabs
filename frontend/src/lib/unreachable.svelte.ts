// Shared "the server didn't answer" flag, for code that cannot throw into an error boundary.
//
// `+error.svelte` covers everything SvelteKit's boundary catches — a failed route-chunk import,
// an error thrown during render. It does *not* catch a rejected promise inside `onMount` or an
// `$effect`, and neither does `<svelte:boundary>`; those are exactly where the route guards run.
// So the guards report through this flag and the root layout renders the same screen, giving both
// paths one destination instead of two.
//
// Same shape and conventions as `online.svelte.ts`: a module-level `$state` (safe here because
// `ssr = false`, so there is no cross-request leak) read fresh at each use site.
const server = $state({ unreachable: false });

/** True while the app has given up reaching the server. Call fresh at each use site (e.g. inside
 *  a `$derived`) so reads stay reactive. */
export function isUnreachable(): boolean {
	return server.unreachable;
}

/** Marks the server as unreachable, which swaps the root layout over to the recovery screen. */
export function reportUnreachable(): void {
	server.unreachable = true;
}

/** Clears the flag. Recovery normally reloads the page instead, so this exists mainly for tests
 *  and for a caller that recovers without a reload. */
export function clearUnreachable(): void {
	server.unreachable = false;
}
