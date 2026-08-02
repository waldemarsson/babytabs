import { beforeEach, describe, expect, it, vi } from 'vitest';
import { goto } from '$app/navigation';
import { getMe, type MeResponse } from '$lib/auth';
import { getCurrentHousehold, type HouseholdResponse } from '$lib/households';
import { requireOnboardedBaby, requireOnboardedUser } from '$lib/guard';

vi.mock('$app/navigation', () => ({ goto: vi.fn() }));

// The guards assert on where they send the user, so `resolve` stays an identity function and the
// expectations below read as plain route paths.
vi.mock('$app/paths', () => ({ resolve: (path: string) => path }));

// Only the two reads the guards branch on are mocked; `needsOnboarding` stays real, since it is
// part of the decision under test.
vi.mock('$lib/auth', async (importOriginal) => ({
	...(await importOriginal<typeof import('$lib/auth')>()),
	getMe: vi.fn()
}));
vi.mock('$lib/households', () => ({ getCurrentHousehold: vi.fn() }));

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
			vitaminDWarningEnabled: true,
			vitaminDWarningHour: 14
		}
	};
}

const NOVA = { id: 'b1', name: 'Nova', birthDate: '2026-06-14', avatarColor: 'sage' } as const;
const ORION = { id: 'b2', name: 'Orion', birthDate: '2026-07-02', avatarColor: 'blue' } as const;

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
