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
		const me = await getMe();
		if (!me) {
			goto(resolve('/login'));
			return null;
		}
		if (needsOnboarding(me)) {
			goto(resolve('/onboarding'));
			return null;
		}

		const household = await getCurrentHousehold();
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
