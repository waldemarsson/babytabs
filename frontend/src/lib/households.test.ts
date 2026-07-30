import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
	getCurrentHousehold,
	invalidateHouseholdCache,
	type HouseholdResponse
} from '$lib/households';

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
		babies: [{ id: 'b1', name: 'Nova', birthDate: '2026-06-14', avatarColor: 'sage' }],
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
