import { describe, expect, it } from 'vitest';
import { postLoginPath } from './post-login';
import type { MeResponse } from './auth';

function me(overrides: Partial<MeResponse> = {}): MeResponse {
	return {
		id: 'user-1',
		email: 'someone@example.com',
		name: 'Someone',
		language: 'en',
		household: { id: 'household-1', memberCount: 1, babyCount: 1 },
		...overrides
	};
}

describe('postLoginPath', () => {
	it('sends a user without a name to onboarding', () => {
		expect(postLoginPath(me({ name: null }))).toBe('/onboarding');
	});

	it('sends a named user without a household to household onboarding', () => {
		expect(postLoginPath(me({ household: null }))).toBe('/onboarding/household');
	});

	it('sends a user whose household has no babies to baby onboarding', () => {
		expect(postLoginPath(me({ household: { id: 'h', memberCount: 1, babyCount: 0 } }))).toBe(
			'/onboarding/baby'
		);
	});

	it('sends a fully onboarded user to the app', () => {
		expect(postLoginPath(me())).toBe('/');
	});

	// Onboarding order matters: a user missing both a name and a household must be asked for the
	// name first, or the household screen appears before we know who is creating it.
	it('prefers the name step over the household step', () => {
		expect(postLoginPath(me({ name: null, household: null }))).toBe('/onboarding');
	});
});
