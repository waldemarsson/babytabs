import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { goto } from '$app/navigation';
import { getMe, type MeResponse } from '#lib/auth.js';
import { getCurrentHousehold, type HouseholdResponse } from '#lib/households.js';
import { requireOnboardedBaby, requireOnboardedUser } from '#lib/guard.js';
import { clearUnreachable, isUnreachable } from '#lib/unreachable.svelte.js';

vi.mock('$app/navigation', () => ({ goto: vi.fn() }));

// The guards assert on where they send the user, so `resolve` stays an identity function and the
// expectations below read as plain route paths.
vi.mock('$app/paths', () => ({ resolve: (path: string) => path }));

// Only the two reads the guards branch on are mocked; `needsOnboarding` stays real, since it is
// part of the decision under test.
vi.mock('#lib/auth.js', async (importOriginal) => ({
	...(await importOriginal<typeof import('#lib/auth.js')>()),
	getMe: vi.fn()
}));
vi.mock('#lib/households.js', () => ({ getCurrentHousehold: vi.fn() }));

const gotoMock = vi.mocked(goto);
const getMeMock = vi.mocked(getMe);
const getCurrentHouseholdMock = vi.mocked(getCurrentHousehold);

function me(overrides: Partial<MeResponse> = {}): MeResponse {
	return {
		id: 'u1',
		email: 'ada@example.com',
		name: 'Ada',
		language: 'en',
		household: { id: 'h1', memberCount: 2, babyCount: 1 },
		...overrides
	};
}

function household(babies: HouseholdResponse['babies']): HouseholdResponse {
	return {
		id: 'h1',
		inviteCode: 'ABC123',
		members: [],
		babies,
		preferences: {
			trackSleep: true,
			trackFeed: true,
			trackDiaper: true,
			trackVitaminD: true,
			trackDevelopment: true,
			vitaminDWarningEnabled: true,
			vitaminDWarningHour: 14
		}
	};
}

const NOVA = {
	id: 'b1',
	name: 'Nova',
	birthDate: '2026-06-14',
	dueDate: null,
	avatarColor: 'sage'
} as const;
const ORION = {
	id: 'b2',
	name: 'Orion',
	birthDate: '2026-07-02',
	dueDate: null,
	avatarColor: 'blue'
} as const;

beforeEach(() => {
	vi.clearAllMocks();
});

// Both guards derive these four from the same single getMe() call.
describe.each([
	['requireOnboardedUser', requireOnboardedUser],
	['requireOnboardedBaby', requireOnboardedBaby]
])('%s — shared checks', (_name, guard) => {
	it('sends a signed-out visitor to the login screen', async () => {
		getMeMock.mockResolvedValue(null);

		expect(await guard()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/login');
	});

	it('sends a user who has not set a name into onboarding', async () => {
		getMeMock.mockResolvedValue(me({ name: null }));

		expect(await guard()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/onboarding');
	});

	it('sends a user with no household to the household step', async () => {
		getMeMock.mockResolvedValue(me({ household: null }));

		expect(await guard()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/onboarding/household');
	});

	it('falls back to the login screen when the identity fetch fails', async () => {
		getMeMock.mockRejectedValue(new Error('offline'));

		expect(await guard()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/login');
	});
});

describe('requireOnboardedUser', () => {
	it('returns the household id without requiring a baby', async () => {
		getMeMock.mockResolvedValue(me({ household: { id: 'h1', memberCount: 1, babyCount: 0 } }));

		expect(await requireOnboardedUser()).toEqual({ householdId: 'h1' });
		expect(gotoMock).not.toHaveBeenCalled();
	});

	it('costs one request — it never fetches the household detail', async () => {
		getMeMock.mockResolvedValue(me());

		await requireOnboardedUser();

		expect(getCurrentHouseholdMock).not.toHaveBeenCalled();
	});
});

describe('requireOnboardedBaby', () => {
	it('sends a household with no babies to the add-baby step', async () => {
		getMeMock.mockResolvedValue(me({ household: { id: 'h1', memberCount: 1, babyCount: 0 } }));

		expect(await requireOnboardedBaby()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/onboarding/baby');
		expect(getCurrentHouseholdMock).not.toHaveBeenCalled();
	});

	it('returns the most recently added baby', async () => {
		getMeMock.mockResolvedValue(me());
		getCurrentHouseholdMock.mockResolvedValue(household([NOVA, ORION]));

		expect(await requireOnboardedBaby()).toEqual(ORION);
		expect(gotoMock).not.toHaveBeenCalled();
	});

	it('sends the user to the household step when the household has vanished', async () => {
		getMeMock.mockResolvedValue(me());
		getCurrentHouseholdMock.mockResolvedValue(null);

		expect(await requireOnboardedBaby()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/onboarding/household');
	});

	// `me.household.babyCount` said there was a baby but the detail disagrees — return null rather
	// than indexing off the end of the array.
	it('returns null when the baby list is empty despite a non-zero count', async () => {
		getMeMock.mockResolvedValue(me());
		getCurrentHouseholdMock.mockResolvedValue(household([]));

		expect(await requireOnboardedBaby()).toBeNull();
	});

	it('falls back to the login screen when the household fetch fails', async () => {
		getMeMock.mockResolvedValue(me());
		getCurrentHouseholdMock.mockRejectedValue(new Error('offline'));

		expect(await requireOnboardedBaby()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/login');
	});
});

// A dead network used to be indistinguishable from a rejected session: both ended at /login. Off
// the household VPN that was the worst possible answer — it claimed the user was signed out and
// sent them to a screen that could not sign them in either.
describe('unreachable server vs. signed-out session', () => {
	/** Answers the `/api/v1/health/live` probe the guard uses to confirm an outage. */
	function stubServer(reachable: boolean) {
		vi.stubGlobal(
			'fetch',
			vi.fn(async () => new Response('', { status: reachable ? 200 : 503 }))
		);
	}

	beforeEach(() => {
		clearUnreachable();
		stubServer(false);
	});

	afterEach(() => {
		vi.unstubAllGlobals();
	});

	it.each([
		['Chrome', 'Failed to fetch'],
		['Safari', 'Load failed'],
		['Firefox', 'NetworkError when attempting to fetch resource.']
	])(
		'reports an outage instead of a redirect when %s cannot reach the server',
		async (_engine, message) => {
			getMeMock.mockRejectedValue(new TypeError(message));

			expect(await requireOnboardedUser()).toBeNull();
			expect(gotoMock).not.toHaveBeenCalled();
			expect(isUnreachable()).toBe(true);
		}
	);

	it('reports an outage when the household fetch cannot reach the server', async () => {
		getMeMock.mockResolvedValue(me());
		getCurrentHouseholdMock.mockRejectedValue(new TypeError('Failed to fetch'));

		expect(await requireOnboardedBaby()).toBeNull();
		expect(gotoMock).not.toHaveBeenCalled();
		expect(isUnreachable()).toBe(true);
	});

	it('still redirects a genuinely signed-out user to the login screen', async () => {
		getMeMock.mockResolvedValue(null);

		expect(await requireOnboardedUser()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/login');
		expect(isUnreachable()).toBe(false);
	});

	// The server answered — it is reachable — so this stays on the old path.
	it('still redirects to the login screen when the server returns an error', async () => {
		getMeMock.mockRejectedValue(new Error('Request failed (500).'));

		expect(await requireOnboardedUser()).toBeNull();
		expect(gotoMock).toHaveBeenCalledWith('/login');
		expect(isUnreachable()).toBe(false);
	});

	// `isNetworkError` matches per-engine message wording, so a server-produced message can collide
	// with it. Believing that would strand the user on "Can't reach BabyTabs" against a healthy
	// server, so the guard confirms with a probe before raising the outage screen.
	it('does not raise an outage when a server-sent message merely looks like a network failure', async () => {
		stubServer(true);
		getMeMock.mockRejectedValue(new Error('Load failed while reading the household.'));

		expect(await requireOnboardedUser()).toBeNull();
		expect(isUnreachable()).toBe(false);
		expect(gotoMock).toHaveBeenCalledWith('/login');
	});

	it('confirms the outage against the server before reporting it', async () => {
		const fetchMock = vi.fn(async () => new Response('', { status: 503 }));
		vi.stubGlobal('fetch', fetchMock);
		getMeMock.mockRejectedValue(new TypeError('Failed to fetch'));

		await requireOnboardedUser();

		expect(fetchMock).toHaveBeenCalledWith(
			'/api/v1/health/live',
			expect.objectContaining({ cache: 'no-store' })
		);
	});
});
