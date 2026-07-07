// Shared onboarding/active-baby guard for pages that require a signed-in, fully-onboarded user
// with at least one baby before they can render. Lifted verbatim from the Today page's inline
// sequence (R11) so the four pages that need it (Today, log/sleep, log/feed,
// log/feed/breastfeed) share one implementation instead of copy-pasting it.

import { goto } from '$app/navigation';
import { resolve } from '$app/paths';
import { getMe, needsOnboarding } from '$lib/auth';
import { getCurrentHousehold, type HouseholdBaby } from '$lib/households';

/** Not signed in -> redirect `/login`, return null. Signed in but needs onboarding -> redirect
 *  `/onboarding`, return null. No household yet -> redirect `/onboarding/household`, return null.
 *  Household with zero babies -> redirect `/onboarding/baby`, return null. Otherwise returns the
 *  most-recently-added baby (last in `household.babies`) with no redirect. Any fetch failure
 *  along the way redirects to `/login`, matching the page's previous inline behavior. */
export async function requireOnboardedBaby(): Promise<HouseholdBaby | null> {
	try {
		// getMe() and getCurrentHousehold() don't depend on each other's data, only on the
		// routing decision made below once both resolve — fire them concurrently to turn 2
		// sequential round trips into 1. Note this means a signed-out/mid-onboarding caller now
		// implicitly relies on getCurrentHousehold()'s 401 rejecting into the catch block below
		// rather than the old code's explicit "only called once signed-in" ordering — if
		// getCurrentHousehold() ever stops rejecting on 401, this guard's signed-out path breaks.
		const [me, household] = await Promise.all([getMe(), getCurrentHousehold()]);
		if (!me) {
			goto(resolve('/login'));
			return null;
		}
		if (needsOnboarding(me)) {
			goto(resolve('/onboarding'));
			return null;
		}

		if (!household) {
			goto(resolve('/onboarding/household'));
			return null;
		}
		if (household.babies.length === 0) {
			goto(resolve('/onboarding/baby'));
			return null;
		}

		return household.babies[household.babies.length - 1] ?? null;
	} catch {
		goto(resolve('/login'));
		return null;
	}
}
