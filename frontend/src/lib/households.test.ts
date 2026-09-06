import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
	getCurrentHousehold,
	invalidateHouseholdCache,
	saveHouseholdPreferences,
	type HouseholdResponse
} from '#lib/households.js';

const HOUSEHOLD_CACHE_TTL_MS = 60_000;

function jsonResponse(body: unknown, status = 200): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: { 'Content-Type': 'application/json' }
	});
}

function household(overrides: Partial<HouseholdResponse> = {}): HouseholdResponse {
	return {
		id: 'h1',
		inviteCode: 'ABC123',
		members: [{ userId: 'u1', name: 'Ada', isAdmin: true, joinedAt: '2026-07-01T10:00:00Z' }],
		babies: [
			{ id: 'b1', name: 'Nova', birthDate: '2026-06-14', dueDate: null, avatarColor: 'sage' }
		],
		preferences: {
			trackSleep: true,
			trackFeed: true,
			trackDiaper: true,
			trackVitaminD: true,
			trackDevelopment: true,
			vitaminDWarningEnabled: true,
			vitaminDWarningHour: 14
		},
		...overrides
	};
}

beforeEach(() => {
	invalidateHouseholdCache();
});

afterEach(() => {
	vi.unstubAllGlobals();
	vi.useRealTimers();
});

describe('getCurrentHousehold', () => {
	it('returns the household', async () => {
		vi.stubGlobal(
			'fetch',
			vi.fn(async () => jsonResponse(household()))
		);

		expect(await getCurrentHousehold()).toMatchObject({ id: 'h1', inviteCode: 'ABC123' });
	});

	// Not having joined a household yet is an ordinary state on the onboarding path, not an error.
	it('returns null rather than throwing when the user has no household', async () => {
		vi.stubGlobal(
			'fetch',
			vi.fn(async () => jsonResponse({ title: 'Not found' }, 404))
		);

		expect(await getCurrentHousehold()).toBeNull();
	});

	it('throws the server message on a real error', async () => {
		vi.stubGlobal(
			'fetch',
			vi.fn(async () => jsonResponse({ title: 'Server error' }, 500))
		);

		await expect(getCurrentHousehold()).rejects.toThrow('Server error');
	});

	it('caches within the TTL', async () => {
		const fetchMock = vi.fn(async () => jsonResponse(household()));
		vi.stubGlobal('fetch', fetchMock);

		await getCurrentHousehold();
		await getCurrentHousehold();

		expect(fetchMock).toHaveBeenCalledTimes(1);
	});

	it('refetches once the TTL has passed', async () => {
		vi.useFakeTimers();
		const fetchMock = vi.fn(async () => jsonResponse(household()));
		vi.stubGlobal('fetch', fetchMock);

		await getCurrentHousehold();
		vi.advanceTimersByTime(HOUSEHOLD_CACHE_TTL_MS + 1);
		await getCurrentHousehold();

		expect(fetchMock).toHaveBeenCalledTimes(2);
	});

	// Another caregiver's device can add a baby or member, and the mutators invalidate rather than
	// waiting out the TTL.
	it('refetches immediately after invalidation', async () => {
		const fetchMock = vi.fn(async () => jsonResponse(household()));
		vi.stubGlobal('fetch', fetchMock);

		await getCurrentHousehold();
		invalidateHouseholdCache();
		await getCurrentHousehold();

		expect(fetchMock).toHaveBeenCalledTimes(2);
	});

	it('clears the cache when the fetch fails, so the next call retries', async () => {
		const fetchMock = vi
			.fn<() => Promise<Response>>()
			.mockRejectedValueOnce(new Error('offline'))
			.mockResolvedValueOnce(jsonResponse(household()));
		vi.stubGlobal('fetch', fetchMock);

		await expect(getCurrentHousehold()).rejects.toThrow('offline');
		expect(await getCurrentHousehold()).toMatchObject({ id: 'h1' });
	});
});

describe('saveHouseholdPreferences', () => {
	/** Routes by URL rather than by call order: `csrfFetch` fetches an antiforgery token that
	 *  `auth.ts` caches across tests, so whether that request happens at all depends on what ran
	 *  before this (see `05-code-quality.md`'s module-cache gotcha). */
	function routedFetch(onPut: () => Response) {
		return vi.fn(async (input: RequestInfo | URL) => {
			const url = String(input);
			if (url.includes('/auth/antiforgery')) return jsonResponse({ token: 'csrf' });
			if (url.includes('/preferences')) return onPut();
			return jsonResponse(household());
		});
	}

	// The one piece of this wrapper that isn't "send JSON, return JSON": without the invalidation,
	// Today would keep serving the pre-save household for up to the full TTL, so a toggle flipped in
	// settings would appear to do nothing for a minute.
	it('invalidates the cache, so Today reads the new preferences rather than the cached ones', async () => {
		const saved = household({
			preferences: { ...household().preferences, trackDiaper: false, vitaminDWarningHour: 20 }
		});
		let householdOnServer = household();
		vi.stubGlobal(
			'fetch',
			vi.fn(async (input: RequestInfo | URL) => {
				const url = String(input);
				if (url.includes('/auth/antiforgery')) return jsonResponse({ token: 'csrf' });
				if (url.includes('/preferences')) {
					householdOnServer = saved;
					return jsonResponse(saved);
				}
				return jsonResponse(householdOnServer);
			})
		);

		await getCurrentHousehold();
		await saveHouseholdPreferences(saved.preferences);

		expect(await getCurrentHousehold()).toMatchObject({
			preferences: { trackDiaper: false, vitaminDWarningHour: 20 }
		});
	});

	it('throws the server message when the save fails', async () => {
		// The 422 shape the API actually returns for a bad hour: `ValidationException.ForField` becomes
		// an `HttpValidationProblemDetails`, so the message lives under `errors`, not `detail`.
		vi.stubGlobal(
			'fetch',
			routedFetch(() =>
				jsonResponse(
					{ errors: { VitaminDWarningHour: ['Warning hour must be between 0 and 23.'] } },
					422
				)
			)
		);

		await expect(saveHouseholdPreferences(household().preferences)).rejects.toThrow(
			'Warning hour must be between 0 and 23.'
		);
	});
});
