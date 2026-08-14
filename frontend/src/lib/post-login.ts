// Where a freshly signed-in user belongs. This used to live inside the /auth/verify page, which
// resolved it with an extra getCurrentHousehold() round trip — unnecessary, since the `me` returned
// by verification already carries the household summary (including babyCount) the decision needs.
// Keeping it pure also makes it testable without a browser or a fetch mock.

import type { MeResponse } from '#lib/auth.js';
import { needsOnboarding } from '#lib/auth.js';

/** The path to land on after a successful sign-in, in onboarding order: name, then household,
 *  then a first baby, then the app itself. */
export function postLoginPath(
	me: MeResponse
): '/' | '/onboarding' | '/onboarding/household' | '/onboarding/baby' {
	if (needsOnboarding(me)) {
		return '/onboarding';
	}
	if (!me.household) {
		return '/onboarding/household';
	}
	return me.household.babyCount > 0 ? '/' : '/onboarding/baby';
}
