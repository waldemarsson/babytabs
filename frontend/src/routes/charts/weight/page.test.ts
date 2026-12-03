import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { invalidateAntiforgeryToken, invalidateMeCache } from '#lib/auth.js';
import { invalidateHouseholdCache } from '#lib/households.js';
import type { Weight } from '#lib/weights.js';
import Page from './+page.svelte';

vi.mock('$app/navigation', () => ({ goto: vi.fn() }));

function jsonResponse(body: unknown): Response {
	return new Response(JSON.stringify(body), {
		headers: { 'Content-Type': 'application/json' }
	});
}

function weight(id: string, measuredOn: string, grams: number): Weight {
	return { id, measuredOn, grams, notes: null, loggedByName: null };
}

/** Stubs `fetch` for the onboarded-baby guard (a baby born 2026-07-30, the user speaking
 *  `language`) and the weights endpoint, which returns `weights` oldest-first. */
function stubApi(weights: Weight[], language = 'en') {
	vi.stubGlobal(
		'fetch',
		vi.fn(async (input: RequestInfo | URL) => {
			const url = String(input);
			if (url.endsWith('/auth/me')) {
				return jsonResponse({
					id: 'u1',
					email: 'ada@example.com',
					name: 'Ada',
					language,
					household: { id: 'h1', memberCount: 1, babyCount: 1 }
				});
			}
			if (url.endsWith('/households/current')) {
				return jsonResponse({
					id: 'h1',
					inviteCode: 'ABC123',
					members: [{ userId: 'u1', name: 'Ada', isAdmin: true, joinedAt: '2026-01-01T00:00:00Z' }],
					babies: [
						{ id: 'b1', name: 'Nova', birthDate: '2026-07-30', dueDate: null, avatarColor: 'sage' }
					],
					preferences: {
						trackSleep: true,
						trackFeed: true,
						trackDiaper: true,
						trackVitaminD: true,
						trackDevelopment: true,
						vitaminDWarningEnabled: true,
						vitaminDWarningHour: 14
					}
				});
			}
			if (url.endsWith('/babies/b1/weights')) return jsonResponse(weights);
			throw new Error(`Unexpected fetch: ${url}`);
		})
	);
}

/** Each row's age line, newest row first; `null` for a row without one. */
function ages(): (string | null)[] {
	return [...document.querySelectorAll('.weight-row')].map(
		(row) => row.querySelector('.weight-age')?.textContent ?? null
	);
}

beforeEach(() => {
	invalidateMeCache();
	invalidateAntiforgeryToken();
	invalidateHouseholdCache();
});

afterEach(() => {
	vi.unstubAllGlobals();
});

describe('weight list', () => {
	it("shows the baby's age on each measurement's date under it", async () => {
		stubApi([
			weight('w1', '2026-07-30', 3500),
			weight('w2', '2026-08-05', 3400),
			weight('w3', '2026-10-03', 5200),
			weight('w4', '2026-12-14', 6900)
		]);
		const screen = await render(Page);

		await expect.element(screen.getByText('6 900 g')).toBeInTheDocument();
		expect(ages()).toEqual(['4mo 2w', '9w 2d', '6d', 'Newborn']);
		// Grams and delta are still on the row.
		await expect.element(screen.getByText('+1 700 g')).toBeInTheDocument();
	});

	it('follows the app language', async () => {
		stubApi([weight('w1', '2026-07-30', 3500), weight('w2', '2026-10-03', 5200)], 'sv');
		const screen = await render(Page);

		await expect.element(screen.getByText('5 200 g')).toBeInTheDocument();
		expect(ages()).toEqual(['9 v 2 d', 'Nyfödd']);
	});

	// Only reachable when the birth date is edited after weights were logged: the forms block it.
	it('renders a reading from before the birth date without an age', async () => {
		stubApi([weight('w1', '2026-07-20', 3300), weight('w2', '2026-08-05', 3400)]);
		const screen = await render(Page);

		await expect.element(screen.getByText('3 300 g')).toBeInTheDocument();
		await expect.element(screen.getByText('Jul 20, 2026')).toBeInTheDocument();
		expect(ages()).toEqual(['6d', null]);
	});
});
