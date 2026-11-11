import { page } from '@vitest/browser/context';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { invalidateAntiforgeryToken, invalidateMeCache } from '#lib/auth.js';
import { invalidateHouseholdCache } from '#lib/households.js';
import Page from './+page.svelte';

const goto = vi.hoisted(() => vi.fn());
vi.mock('$app/navigation', () => ({ goto }));

function jsonResponse(body: unknown, status = 200): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: { 'Content-Type': 'application/json' }
	});
}

const me = {
	id: 'u1',
	email: 'ada@example.com',
	name: 'Ada',
	language: 'en',
	household: { id: 'h1', memberCount: 2, babyCount: 1 }
};

/** The Stockholm calendar date `days` before today, as a birth date. */
function birthDateDaysAgo(days: number): string {
	const at = new Date();
	at.setUTCDate(at.getUTCDate() - days);
	return at.toISOString().slice(0, 10);
}

/**
 * Stubs everything Today fetches. `trackDevelopment` is the switch under test in half these cases,
 * so it is a parameter rather than a constant.
 */
function stubApi(
	options: { birthDate?: string; trackDevelopment?: boolean; breastfeeding?: boolean } = {}
) {
	const leapRequests: string[] = [];
	const eventRequests: string[] = [];
	// Set by a sleep start, so later `/today` fetches report it as running — as the server would.
	let runningSleepStartedAt: string | null = null;

	const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
		const url = String(input);
		if (url.endsWith('/auth/antiforgery')) return jsonResponse({ token: 'tok-1' });
		if (url.endsWith('/auth/me')) return jsonResponse(me);
		if (url.endsWith('/households/current')) {
			return jsonResponse({
				id: 'h1',
				inviteCode: 'ABC123',
				members: [{ userId: 'u1', name: 'Ada', isAdmin: true, joinedAt: '2026-01-01T00:00:00Z' }],
				babies: [
					{
						id: 'b1',
						name: 'Nova',
						birthDate: options.birthDate ?? birthDateDaysAgo(63),
						dueDate: null,
						avatarColor: 'sage'
					}
				],
				preferences: {
					trackSleep: true,
					trackFeed: true,
					trackDiaper: true,
					trackVitaminD: true,
					trackDevelopment: options.trackDevelopment ?? true,
					vitaminDWarningEnabled: true,
					vitaminDWarningHour: 14
				}
			});
		}
		if (url.includes('/leaps')) {
			leapRequests.push(url);
			return jsonResponse({ marks: [] });
		}
		if (url.includes('/today')) {
			return jsonResponse({
				lastSleep: runningSleepStartedAt && {
					eventId: 'e1',
					isActive: true,
					startedAt: runningSleepStartedAt,
					endedAt: null,
					durationMinutes: null
				},
				lastFeed: options.breastfeeding
					? {
							kind: 'breastfeed',
							eventId: 'f1',
							at: new Date().toISOString(),
							isActive: true,
							leftMinutes: 0,
							rightMinutes: 0,
							currentSide: 'left',
							currentSideStartedAt: new Date().toISOString(),
							isPaused: false
						}
					: null,
				lastDiaper: null,
				suggestedNextBreastSide: null,
				diaperCounts: { total: 0, pee: 0, poop: 0, empty: 0 },
				vitaminD: null
			});
		}
		if (url.endsWith('/sleep/start')) {
			runningSleepStartedAt = new Date().toISOString();
			return jsonResponse({ id: 'e1', startTime: runningSleepStartedAt, endTime: null });
		}
		if (url.includes('/events')) {
			eventRequests.push(url);
			return jsonResponse([]);
		}
		throw new Error(`Unexpected fetch: ${url}`);
	});

	vi.stubGlobal('fetch', fetchMock);
	return { leapRequests, eventRequests };
}

beforeEach(() => {
	invalidateMeCache();
	invalidateAntiforgeryToken();
	invalidateHouseholdCache();
});

afterEach(() => {
	vi.unstubAllGlobals();
	goto.mockClear();
});

describe('Today: the development block', () => {
	it('names the week and what is changing', async () => {
		// 63 days puts the baby in week 9.
		stubApi({ birthDate: birthDateDaysAgo(63) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();
		await expect.element(screen.getByText('Colour arrives')).toBeInTheDocument();
	});

	// The position is the decision: it is the answer to "what is changing this week", which only
	// works if it comes before the things you press twelve times a day.
	it('sits between the header and the action tiles', async () => {
		stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();

		const block = document.querySelector('.development')!;
		const grid = document.querySelector('.status-grid')!;

		expect(block).not.toBeNull();
		expect(grid).not.toBeNull();
		expect(block.compareDocumentPosition(grid) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
		expect(block.getBoundingClientRect().bottom).toBeLessThanOrEqual(
			grid.getBoundingClientRect().top
		);
	});

	// The whole point of the merge: at ~44px it can afford the position the 140px leap card could
	// not, so the tiles must not have been pushed off a small screen.
	it('leaves the action tiles reachable without scrolling on a small phone', async () => {
		// `page.viewport` and not `window.resizeTo`: the latter is a no-op for a non-popup window, so
		// the assertion below would silently run against whatever the default viewport happened to be.
		await page.viewport(375, 667);
		stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();

		const grid = document.querySelector('.status-grid')!;
		expect(window.innerHeight).toBe(667);
		expect(grid.getBoundingClientRect().bottom).toBeLessThanOrEqual(window.innerHeight);
	});

	it('renders exactly one development surface, never a block and a card', async () => {
		stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();

		// One block, and one row inside it — a second development surface would show as either.
		expect(document.querySelectorAll('.development')).toHaveLength(1);
		expect(document.querySelectorAll('.development .line')).toHaveLength(1);
	});

	// Marking moved to the overview with the merge. Today is read-only about development.
	it('carries no mark control', async () => {
		stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();

		expect(document.body.textContent).not.toContain('Mark as started');
		expect(document.body.textContent).not.toContain('Mark as done');
	});

	// Two ways in, and no fourth header icon: the leaps icon was repointed rather than added to.
	it('opens the development overview from the header icon', async () => {
		stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();

		await screen.getByRole('button', { name: 'Development' }).click();

		expect(goto).toHaveBeenCalledWith('/development');
	});

	it('opens the development overview when the block is tapped', async () => {
		stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();

		await screen.getByRole('button', { name: 'What is changing this week' }).click();

		expect(goto).toHaveBeenCalledWith('/development');
	});

	describe('with the preference switched off', () => {
		it('shows no block and no header icon', async () => {
			stubApi({ trackDevelopment: false });
			const screen = await render(Page);

			// Wait for the screen itself before asserting an absence, or this passes on an empty page.
			await expect.element(screen.getByText('Nova')).toBeInTheDocument();

			expect(document.querySelector('.development')).toBeNull();
			expect(document.body.textContent).not.toContain('Colour arrives');
			await expect
				.element(screen.getByRole('button', { name: 'Development' }))
				.not.toBeInTheDocument();
		});

		it('does not fetch leap marks it has nowhere to show', async () => {
			const { leapRequests } = stubApi({ trackDevelopment: false });
			const screen = await render(Page);
			await expect.element(screen.getByText('Nova')).toBeInTheDocument();

			expect(leapRequests).toHaveLength(0);
		});
	});
});

describe('Today: starting a sleep', () => {
	// The running sleep's timeline row is the way into its start-time editor, so it must appear
	// without waiting for a pull or a resume.
	it('refetches the timeline', async () => {
		const { eventRequests } = stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Nova')).toBeInTheDocument();
		await vi.waitFor(() => expect(eventRequests.length).toBeGreaterThan(0));
		const before = eventRequests.length;

		await screen.getByRole('button', { name: /^Sleep/ }).click();

		await vi.waitFor(() => expect(eventRequests.length).toBeGreaterThan(before));
	});

	it('opens the running sleep from its hero card', async () => {
		stubApi({});
		const screen = await render(Page);
		await expect.element(screen.getByText('Nova')).toBeInTheDocument();

		await screen.getByRole('button', { name: /^Sleep/ }).click();
		await screen.getByRole('button', { name: /Nova is sleeping/ }).click();

		expect(goto).toHaveBeenCalledWith('/log/sleep');
	});
});

describe('Today: a running breastfeed', () => {
	it('opens the running breastfeed from its hero card', async () => {
		stubApi({ breastfeeding: true });
		const screen = await render(Page);

		await screen.getByRole('button', { name: /Nova is feeding/ }).click();

		expect(goto).toHaveBeenCalledWith('/log/feed/breastfeed');
	});
});
