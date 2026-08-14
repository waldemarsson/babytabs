// Shared onboarding/active-baby route guards for pages that require a signed-in, fully-onboarded
// user before they can render. Both guards below derive every redirect decision from a single
// `getMe()` call (its `household` summary field) rather than a parallel `getCurrentHousehold()`
// fetch, so routing guards cost one request, not two — `getCurrentHousehold()` is only called
// (by `requireOnboardedBaby()`) once the guard checks already pass, to fetch the actual baby
// detail those screens render.

import { goto } from '$app/navigation';
import { resolve } from '$app/paths';
import { getMe, needsOnboarding, type MeResponse } from '#lib/auth.js';
import { getCurrentHousehold, type HouseholdBaby } from '#lib/households.js';
import { isNetworkError, probeServer } from '#lib/reachability.js';
import { reportUnreachable } from '#lib/unreachable.svelte.js';

/** True if `error` was a dead network rather than a rejected session — in which case the guard
 *  reports the outage instead of redirecting.
 *
 *  These guards used to funnel *every* failure into `goto('/login')`, which is right for a 401 and
 *  actively misleading for an unreachable server: it told a user whose VPN was down that they were
 *  signed out, and dropped them on a login screen that could not work either. `reportUnreachable()`
 *  raises the recovery screen instead — via the shared flag rather than a throw, because these run
 *  inside component lifecycle where a rejection reaches no error boundary at all.
 *
 *  The message is only ever a hint, so it is confirmed against the server before being believed —
 *  the same hint-then-probe shape `ErrorScreen.svelte` uses, and for the same reason:
 *  `isNetworkError` matches per-engine wording, so a server-produced message that happened to
 *  contain one of those phrases would otherwise raise the outage screen against a perfectly
 *  healthy server. That mistake would also stick, since the recovery loop reloads, hits the same
 *  error, and then finds its own auto-reload guard tripped. One extra request, only on a path that
 *  has already failed. */
async function handledAsUnreachable(error: unknown): Promise<boolean> {
	if (!isNetworkError(error) || (await probeServer())) {
		return false;
	}
	reportUnreachable();
	return true;
}

/** Signed-in + name set + household exists, redirecting to `/login`/`/onboarding`/
 *  `/onboarding/household` otherwise. A failure the server *answered* still redirects to `/login`;
 *  a failure that never reached the server reports an outage instead and issues no redirect (see
 *  `handledAsUnreachable`). Returns the resolved `me` (with a non-null `household`) when all checks
 *  pass, or `null` after already issuing a redirect or raising the outage screen. */
async function resolveOnboardedHousehold(): Promise<
	(MeResponse & { household: NonNullable<MeResponse['household']> }) | null
> {
	try {
		const me = await getMe();
		if (!me) {
			goto(resolve('/login'));
			return null;
		}
		if (needsOnboarding(me)) {
			goto(resolve('/onboarding'));
			return null;
		}
		if (!me.household) {
			goto(resolve('/onboarding/household'));
			return null;
		}

		return { ...me, household: me.household };
	} catch (error) {
		if (!(await handledAsUnreachable(error))) {
			goto(resolve('/login'));
		}
		return null;
	}
}

/** Same checks as `resolveOnboardedHousehold()`, but does not require `babyCount > 0` — used by
 *  the Settings/Account/Household/Babies-list screens, which are reachable before the user has
 *  added a baby (Babies list is exactly where they'd add the first one). */
export async function requireOnboardedUser(): Promise<{ householdId: string } | null> {
	const me = await resolveOnboardedHousehold();
	return me ? { householdId: me.household.id } : null;
}

/** Not signed in -> redirect `/login`, return null. Signed in but needs onboarding -> redirect
 *  `/onboarding`, return null. No household yet -> redirect `/onboarding/household`, return null.
 *  Household with zero babies -> redirect `/onboarding/baby`, return null. Otherwise returns the
 *  most-recently-added baby (last in `household.babies`) with no redirect. */
export async function requireOnboardedBaby(): Promise<HouseholdBaby | null> {
	const me = await resolveOnboardedHousehold();
	if (!me) {
		return null;
	}

	if (me.household.babyCount === 0) {
		goto(resolve('/onboarding/baby'));
		return null;
	}

	try {
		const household = await getCurrentHousehold();
		if (!household) {
			goto(resolve('/onboarding/household'));
			return null;
		}
		return household.babies[household.babies.length - 1] ?? null;
	} catch (error) {
		if (!(await handledAsUnreachable(error))) {
			goto(resolve('/login'));
		}
		return null;
	}
}
