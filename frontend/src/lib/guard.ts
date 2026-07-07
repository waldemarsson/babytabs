// Shared onboarding/active-baby route guards for pages that require a signed-in, fully-onboarded
// user before they can render. Both guards below derive every redirect decision from a single
// `getMe()` call (its `household` summary field) rather than a parallel `getCurrentHousehold()`
// fetch, so routing guards cost one request, not two — `getCurrentHousehold()` is only called
// (by `requireOnboardedBaby()`) once the guard checks already pass, to fetch the actual baby
// detail those screens render.

import { goto } from '$app/navigation';
import { resolve } from '$app/paths';
import { getMe, needsOnboarding, type MeResponse } from '$lib/auth';
import { getCurrentHousehold, type HouseholdBaby } from '$lib/households';

/** Signed-in + name set + household exists, redirecting to `/login`/`/onboarding`/
 *  `/onboarding/household` otherwise (any fetch failure redirects to `/login`, matching the
 *  screens' previous inline behavior). Returns the resolved `me` (with a non-null `household`)
 *  when all checks pass, or `null` after already issuing a redirect. */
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
	} catch {
		goto(resolve('/login'));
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
	} catch {
		goto(resolve('/login'));
		return null;
	}
}
