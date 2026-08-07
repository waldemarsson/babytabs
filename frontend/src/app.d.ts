// See https://svelte.dev/docs/kit/types#app.d.ts
// for information about these interfaces
declare global {
	namespace App {
		// Widened from SvelteKit's default `{ message }` so the error page can branch. Populated
		// by `handleError` in `src/hooks.client.ts` — see the note there on why the default is
		// not enough in a production build.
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
