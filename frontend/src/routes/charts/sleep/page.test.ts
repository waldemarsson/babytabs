import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { appDateString } from '#lib/app-timezone.js';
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

/** `n` oldest-first days, each with `minutes` of sleep — the history endpoint's shape. */
function historyRows(n: number, minutes: number): { date: string; totalMinutes: number }[] {
	return Array.from({ length: n }, (_, i) => {
		const d = new Date(Date.UTC(2026, 6, 1 + i));
		return { date: d.toISOString().slice(0, 10), totalMinutes: minutes };
	});
}

/** Stubs `fetch` for the onboarded-baby guard and routes every sleep-history request to
 *  `respond`, so a test decides each response (and when it arrives). The real `listSleepHistory`
 *  runs, which is what lets the URL it builds be asserted. */
function stubApi(respond: (days: number) => Promise<Response> | Response) {
	const historyUrls: string[] = [];

	const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
		const url = String(input);
		if (url.endsWith('/auth/me')) {
			return jsonResponse({
				id: 'u1',
				email: 'ada@example.com',
				name: 'Ada',
				language: 'en',
				household: { id: 'h1', memberCount: 1, babyCount: 1 }
			});
		}
		if (url.endsWith('/households/current')) {
			return jsonResponse({
				id: 'h1',
				inviteCode: 'ABC123',
				members: [{ userId: 'u1', name: 'Ada', isAdmin: true, joinedAt: '2026-01-01T00:00:00Z' }],
				babies: [
					{ id: 'b1', name: 'Nova', birthDate: '2026-01-01', dueDate: null, avatarColor: 'sage' }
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
		if (url.includes('/sleep/history')) {
			historyUrls.push(url);
			const days = Number(new URL(url, 'http://localhost').searchParams.get('days'));
			return respond(days);
		}
		throw new Error(`Unexpected fetch: ${init?.method ?? 'GET'} ${url}`);
	});

	vi.stubGlobal('fetch', fetchMock);
	return historyUrls;
}

function barCount(): number {
	return document.querySelectorAll('.hit').length;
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

describe('sleep history screen', () => {
	it('fetches the trailing 30 days ending today from the sleep history endpoint by default', async () => {
		const historyUrls = stubApi((days) => jsonResponse(historyRows(days, 600)));
		const screen = await render(Page);

		await expect.element(screen.getByRole('img', { name: 'Sleep per day' })).toBeInTheDocument();
		expect(historyUrls).toEqual([
			`/api/v1/babies/b1/sleep/history?endDate=${appDateString(new Date())}&days=30`
		]);
		expect(barCount()).toBe(30);
		await expect
			.element(screen.getByRole('button', { name: '30 days' }))
			.toHaveAttribute('aria-pressed', 'true');
		await expect
			.element(screen.getByRole('link', { name: 'Sleep' }))
			.toHaveAttribute('aria-current', 'page');
	});

	it.each([
		[7, '7 days'],
		[90, '90 days']
	])('refetches %i days when that range is chosen, and marks it pressed', async (days, label) => {
		const historyUrls = stubApi((n) => jsonResponse(historyRows(n, 600)));
		const screen = await render(Page);
		await expect.element(screen.getByRole('img', { name: 'Sleep per day' })).toBeInTheDocument();

		await screen.getByRole('button', { name: label }).click();

		await expect.poll(barCount).toBe(days);
		expect(historyUrls).toHaveLength(2);
		expect(historyUrls[1]).toMatch(
			new RegExp(`/babies/b1/sleep/history\\?endDate=.+&days=${days}$`)
		);
		await expect
			.element(screen.getByRole('button', { name: label }))
			.toHaveAttribute('aria-pressed', 'true');
		await expect
			.element(screen.getByRole('button', { name: '30 days' }))
			.toHaveAttribute('aria-pressed', 'false');
	});

	it('shows the empty state instead of a flat chart when every day is zero', async () => {
		stubApi((days) => jsonResponse(historyRows(days, 0)));
		const screen = await render(Page);

		await expect.element(screen.getByText('No sleep logged yet')).toBeInTheDocument();
		await expect
			.element(
				screen.getByText('Completed sleeps in this range will show up here as a daily chart.')
			)
			.toBeInTheDocument();
		expect(document.querySelector('svg[role="img"]')).toBeNull();
	});

	it('shows an error when the history request fails', async () => {
		stubApi(() => jsonResponse({ title: 'Internal Server Error' }, 500));
		const screen = await render(Page);

		await expect
			.element(screen.getByRole('alert'))
			.toHaveTextContent('Could not load the sleep history.');
		expect(document.querySelector('svg[role="img"]')).toBeNull();
	});

	it('ignores a slow earlier response that arrives after a later range was chosen', async () => {
		let resolveThirty: (res: Response) => void = () => {};
		stubApi((days) =>
			days === 30
				? new Promise<Response>((resolve) => {
						resolveThirty = resolve;
					})
				: jsonResponse(historyRows(days, 600))
		);
		const screen = await render(Page);

		await screen.getByRole('button', { name: '7 days' }).click();
		await expect.poll(barCount).toBe(7);

		resolveThirty(jsonResponse(historyRows(30, 600)));
		// Give the stale response every chance to land before asserting it didn't.
		await new Promise((resolve) => setTimeout(resolve, 50));

		expect(barCount()).toBe(7);
		await expect
			.element(screen.getByRole('button', { name: '7 days' }))
			.toHaveAttribute('aria-pressed', 'true');
	});
});
