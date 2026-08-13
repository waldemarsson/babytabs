// See https://svelte.dev/docs/kit/types#app.d.ts
// for information about these interfaces
declare global {
	namespace App {
		// Widened from SvelteKit's default `{ status: number; message: string }` (status is
		// required there and merges in unchanged — nothing here needs to redeclare it) so the
		// error page can also branch on `kind`. `message`/`kind` are populated by `handleError` in
		// src/hooks.client.ts — see the note there on why the default `message` is not enough in a
		// production build. `+error.svelte` reads `status` from `page.status` directly, not from
		// this interface.
		interface Error {
			message: string;
			/** Best-effort classification. The error page's live probe overrides it. */
			kind: 'unreachable' | 'generic';
		}
		// interface Locals {}
		// interface PageData {}
		// interface PageState {}
		// interface Platform {}
	}
}

export {};
