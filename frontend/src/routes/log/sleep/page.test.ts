import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { invalidateAntiforgeryToken, invalidateMeCache } from '#lib/auth.js';
import { formatDuration, toDatetimeLocalValue } from '#lib/format.js';
import { invalidateHouseholdCache } from '#lib/households.js';
import { t } from '#lib/i18n/state.svelte.js';
import Page from './+page.svelte';

const goto = vi.hoisted(() => vi.fn());
vi.mock('$app/navigation', () => ({ goto }));

function jsonResponse(body: unknown, status = 200): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: { 'Content-Type': 'application/json' }
	});
}

const startedAt = new Date(Date.now() - 30 * 60_000).toISOString();

function stubApi() {
	const patches: { url: string; body: { startTime?: string } }[] = [];

	const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
		const url = String(input);
		if (url.endsWith('/auth/antiforgery')) return jsonResponse({ token: 'tok-1' });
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
		if (url.includes('/today')) {
			return jsonResponse({
				lastSleep: { eventId: 's1', isActive: true, startedAt, endedAt: null, durationMinutes: 30 },
				lastFeed: null,
				lastDiaper: null,
				suggestedNextBreastSide: null,
				diaperCounts: { total: 0, pee: 0, poop: 0, empty: 0 },
				vitaminD: null
			});
		}
		if (url.endsWith('/events/s1') && init?.method === 'PATCH') {
			const body = JSON.parse(String(init.body)) as { startTime?: string };
			patches.push({ url, body });
			return jsonResponse({
				id: 's1',
				type: 'sleep',
				startTime: body.startTime,
				endTime: null,
				notes: null,
				detail: { kind: 'sleep', durationMinutes: 90 },
				loggedByName: 'Ada',
				dayMinutes: null
			});
		}
		throw new Error(`Unexpected fetch: ${init?.method ?? 'GET'} ${url}`);
	});

	vi.stubGlobal('fetch', fetchMock);
	return patches;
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

describe('running sleep screen', () => {
	it('has a back button that returns to Today without stopping the sleep', async () => {
		stubApi();
		const screen = await render(Page);

		await screen.getByRole('button', { name: 'Back' }).click();

		expect(goto).toHaveBeenCalledWith('/');
		expect(vi.mocked(fetch).mock.calls.some(([, init]) => init?.method === 'POST')).toBe(false);
	});

	it('saves an edited start time and shows the new elapsed time', async () => {
		const patches = stubApi();
		const screen = await render(Page);

		await screen.getByRole('button', { name: 'Change start time' }).click();
		const newStart = new Date(Date.now() - 90 * 60_000);
		await screen.getByLabelText('Start time').fill(toDatetimeLocalValue(newStart.toISOString()));
		await screen.getByRole('button', { name: 'Save' }).click();

		// The datetime-local field drops seconds, so the new start is 90–91 minutes back.
		await expect.poll(() => patches).toHaveLength(1);
		const subtitle = screen.getByText(/^Started /);
		await expect
			.poll(() =>
				[90, 91]
					.map((m) => t().log.sleep.startedAgo(formatDuration(m * 60_000)))
					.includes(subtitle.element().textContent?.trim() ?? '')
			)
			.toBe(true);
		expect(Object.keys(patches[0]!.body)).toEqual(['startTime']);
		await expect.element(screen.getByLabelText('Start time')).not.toBeInTheDocument();
	});

	it('rejects a start time in the future without calling the server', async () => {
		const patches = stubApi();
		const screen = await render(Page);

		await screen.getByRole('button', { name: 'Change start time' }).click();
		const future = new Date(Date.now() + 60 * 60_000);
		await screen.getByLabelText('Start time').fill(toDatetimeLocalValue(future.toISOString()));
		await screen.getByRole('button', { name: 'Save' }).click();

		await expect
			.element(screen.getByRole('alert'))
			.toHaveTextContent("The start time can't be in the future.");
		expect(patches).toHaveLength(0);
	});

	it('cancels the edit without saving', async () => {
		const patches = stubApi();
		const screen = await render(Page);

		await screen.getByRole('button', { name: 'Change start time' }).click();
		await screen.getByRole('button', { name: 'Cancel' }).click();

		await expect.element(screen.getByLabelText('Start time')).not.toBeInTheDocument();
		// Unchanged start: still about half an hour (the clock may have ticked a minute since setup).
		const subtitle = screen.getByText(/^Started /);
		await expect.element(subtitle).toBeInTheDocument();
		expect([30, 31].map((m) => t().log.sleep.startedAgo(formatDuration(m * 60_000)))).toContain(
			subtitle.element().textContent?.trim()
		);
		expect(patches).toHaveLength(0);
	});
});
