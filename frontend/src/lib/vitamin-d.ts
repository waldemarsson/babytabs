import { csrfFetch, parseErrorMessage } from '#lib/auth.js';
import type { EventResponse } from '#lib/events.js';

const API = '/api/v1';

/** Thrown when `POST /vitamin-d` answers `409` — another caregiver (or another tap from this one)
 *  already logged today's dose. The route catches this and refreshes to the taken state instead of
 *  surfacing a raw error (see the vitamin-d-and-home-tiles spec's simultaneous-tap edge case); any
 *  other failure keeps the server's parsed message via the ordinary `Error`. */
export class VitaminDAlreadyLoggedError extends Error {}

/** Logs the shared once-per-Stockholm-day vitamin D dose. The route accepts no body — the dose
 *  and its timestamp are both server-decided (fixed drops, server clock). */
export async function logVitaminD(babyId: string): Promise<EventResponse> {
	const res = await csrfFetch(`${API}/babies/${babyId}/vitamin-d`, { method: 'POST' });
	if (!res.ok) {
		const message = await parseErrorMessage(res);
		if (res.status === 409) {
			throw new VitaminDAlreadyLoggedError(message);
		}
		throw new Error(message);
	}
	return res.json();
}

/** Orchestrates one tap of the vitamin D strip: post the dose, then refresh Today so it reflects
 *  the new state. A `VitaminDAlreadyLoggedError` (409) means another caregiver — or another tap
 *  from this device — already won the race; that case still refreshes to the taken state rather
 *  than surfacing the conflict as an error (the spec's simultaneous-tap edge case). If *that*
 *  recovery refresh itself fails (e.g. the network drops between the conflict and the refresh),
 *  the failure is returned rather than silently discarded — otherwise the strip would sit in its
 *  stale untaken state, still tappable, with nothing on screen explaining why.
 *
 *  Returns the message to show as `vitaminDActionError`, or `''` on success. `post`/`refresh` are
 *  injected rather than called directly so this stays unit-testable without mocking `fetch` or
 *  `$app/navigation` — the route (`+page.svelte`, which has no browser test harness) is the only
 *  real caller. */
export async function logVitaminDWithRecovery(
	post: () => Promise<unknown>,
	refresh: () => Promise<void>
): Promise<string> {
	try {
		await post();
		await refresh();
		return '';
	} catch (err) {
		if (err instanceof VitaminDAlreadyLoggedError) {
			try {
				await refresh();
				return '';
			} catch (refreshErr) {
				return refreshErr instanceof Error ? refreshErr.message : String(refreshErr);
			}
		}
		return err instanceof Error ? err.message : String(err);
	}
}
