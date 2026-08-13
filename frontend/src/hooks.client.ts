import type { HandleClientError } from '@sveltejs/kit/hooks';
import { isNetworkError } from '#lib/reachability.js';

/** Extracts what the thrown value actually said, or `''` when it said nothing usable.
 *
 *  Empty rather than a stand-in like "Unknown error": every user-facing string in this app comes
 *  from the dictionary, and this module has no business inventing English copy. `ErrorScreen`
 *  substitutes `errorPage.generic.unknownError` when it sees an empty message. */
function toMessage(error: unknown): string {
	try {
		if (error instanceof Error && error.message) {
			return error.message;
		}
		if (typeof error === 'string' && error) {
			return error;
		}
	} catch {
		// A thrown value with a hostile getter. Fall through — see the note on never throwing.
	}
	return '';
}

/**
 * Shapes every unhandled client error into `App.Error` before `+error.svelte` sees it.
 *
 * This hook is not optional plumbing. SvelteKit replaces error messages with the literal
 * `"Internal Error"` in production builds (the real one is only console-logged), so without it
 * the error page could neither tell the user what went wrong nor let us tell a dead VPN from a
 * genuine bug after the fact.
 *
 * `kind` is a best-effort hint, not a verdict: it is derived from error wording, which varies by
 * engine. `+error.svelte` runs a live reachability probe and overrides it in either direction,
 * so a hint that is wrong costs a brief wrong first paint and nothing more.
 *
 * Must never throw — it runs only when something has *already* failed, and throwing here drops
 * the user back on SvelteKit's bare fallback page.
 */
// `satisfies` rather than an annotation: SvelteKit types the hook as returning
// `MaybePromise<AppErrorWithOptionalDefaults | ...>`, which would hide `message`/`kind` from every
// caller and test. This keeps the concrete return type visible while still proving the hook fits
// the contract.
export const handleError = ((input) => {
	// Only `kind: 'unknown'` is a raw value thrown by app code — the case this hook exists for,
	// where a production build would otherwise replace the message with "Internal Error".
	//
	// SvelteKit 3 also routes *app* errors (the `error()` helper) and *framework* errors (a 404,
	// say) through here, which SvelteKit 2 did not. Those already carry a safe message of their
	// own, and their payload is not a thrown value at all — running it through `toMessage` yields
	// `''` and overwrites, e.g., a 404's "Not Found" with nothing. Omitting `message` inherits
	// theirs instead. `kind` is still required by `App.Error`, so it is always returned.
	if (input.kind !== 'unknown') {
		return { kind: 'generic' };
	}

	const { error } = input;
	return {
		message: toMessage(error),
		kind: isNetworkError(error) ? 'unreachable' : 'generic'
	};
}) satisfies HandleClientError;
