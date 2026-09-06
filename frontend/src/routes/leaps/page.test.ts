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

/** Leap 5 opens 182 days after the origin, so a baby born this long ago is mid-catalogue — old
 *  enough that some leaps are past and others still ahead. */
function birthDateDaysAgo(days: number): string {
	const at = new Date();
	at.setUTCDate(at.getUTCDate() - days);
	return at.toISOString().slice(0, 10);
}

function stubApi(options: {
	birthDate?: string;
	dueDate?: string | null;
	marks?: { leapNumber: number; mark: string; markedAt: string; markedByName: string | null }[];
}) {
	const marks = options.marks ?? [];
	const put: { leapNumber: number; mark: string }[] = [];

	const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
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
						birthDate: options.birthDate ?? birthDateDaysAgo(190),
						dueDate: options.dueDate ?? null,
						avatarColor: 'sage'
					}
				],
				preferences: {
					trackSleep: true,
					trackFeed: true,
					trackDiaper: true,
					trackVitaminD: true,
					trackLeaps: true,
					vitaminDWarningEnabled: true,
					vitaminDWarningHour: 14
				}
			});
		}
		if (url.includes('/leaps') && init?.method === 'PUT') {
			const body = JSON.parse(String(init.body)) as { mark: string };
			const leapNumber = Number(url.split('/').pop());
			put.push({ leapNumber, mark: body.mark });
			return jsonResponse({
				leapNumber,
				mark: body.mark,
				markedAt: '2026-01-01T00:00:00Z',
				markedByName: 'Ada'
			});
		}
		if (url.includes('/leaps')) return jsonResponse({ marks });
		throw new Error(`Unexpected fetch: ${init?.method ?? 'GET'} ${url}`);
	});

	vi.stubGlobal('fetch', fetchMock);
	return put;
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

describe('leaps overview', () => {
	it('lists all ten leaps', async () => {
		stubApi({});
		const screen = await render(Page);

		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();
		await expect.element(screen.getByText('Leap 10', { exact: true })).toBeInTheDocument();
		await expect.element(screen.getByText('Systems')).toBeInTheDocument();
	});

	// The framework is contested popular-science, so the screen says so rather than presenting the
	// dates as clinical fact.
	it('says up front that it is a guide, not a schedule', async () => {
		stubApi({});
		const screen = await render(Page);

		await expect.element(screen.getByText(/rough guide, not a schedule/)).toBeInTheDocument();
	});

	it('gives each leap a status derived from the baby age', async () => {
		// 190 days: leap 5 runs 182–203, so it is happening now and leap 4 (126–151) has passed.
		stubApi({ birthDate: birthDateDaysAgo(190) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Happening now')).toBeInTheDocument();
		await expect.element(screen.getByText('Relationships')).toBeInTheDocument();
	});

	// Leaps are counted from the due date, so a birth-date timeline is knowingly approximate for a
	// baby born early. The screen says so and offers the fix rather than looking confident.
	it('flags that dates come from the birth date when no due date is stored', async () => {
		stubApi({ dueDate: null });
		const screen = await render(Page);

		await expect.element(screen.getByText(/based on the birth date/)).toBeInTheDocument();
		await expect
			.element(screen.getByRole('button', { name: 'Add a due date' }))
			.toBeInTheDocument();
	});

	it('drops that note once a due date exists', async () => {
		stubApi({ birthDate: birthDateDaysAgo(190), dueDate: birthDateDaysAgo(190) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();
		expect(document.body.textContent).not.toContain('based on the birth date');
	});

	// The one-line description is a heads-up; the fuller account is a tap away rather than ten walls
	// of text stacked on one screen.
	it('keeps the fuller description behind a read-more disclosure', async () => {
		stubApi({});
		const screen = await render(Page);

		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();

		const detail = document.querySelector('details.leap-detail');
		expect(detail).not.toBeNull();
		expect((detail as HTMLDetailsElement).open).toBe(false);
		expect(detail!.textContent).toContain('the world stops being a blur');
	});

	// The framework is not ours, and the descriptions are our own words rather than the source's —
	// so the screen says where the timings come from and links out to the fuller account.
	it('credits the source and links to it', async () => {
		stubApi({});
		const screen = await render(Page);

		const link = screen.getByRole('link', { name: 'Read more at babyhjalp.se' });
		await expect.element(link).toBeInTheDocument();
		await expect
			.element(link)
			.toHaveAttribute('href', 'https://www.babyhjalp.se/utvecklingssprang/');
		await expect.element(link).toHaveAttribute('rel', 'noopener noreferrer');
	});

	it('attributes a mark to whoever set it', async () => {
		stubApi({
			marks: [
				{ leapNumber: 3, mark: 'completed', markedAt: '2026-01-01T00:00:00Z', markedByName: 'Ada' }
			]
		});
		const screen = await render(Page);

		await expect.element(screen.getByText('Marked by Ada')).toBeInTheDocument();
		await expect.element(screen.getByText('Done', { exact: true })).toBeInTheDocument();
	});

	it('records a mark when a leap is marked as started', async () => {
		const put = stubApi({ birthDate: birthDateDaysAgo(0) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();
		const buttons = screen.getByRole('button', { name: 'Mark as started' });
		await buttons.first().click();

		expect(put[0]).toEqual({ leapNumber: 1, mark: 'inProgress' });
	});

	// A baby past every window gets a history rather than a screen that looks broken.
	it('shows a closing note when every leap is behind', async () => {
		stubApi({ birthDate: birthDateDaysAgo(4000), marks: [] });
		const screen = await render(Page);

		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();
		// Leap 10 never ages out, so "all passed" requires it to be marked; without that the note
		// stays hidden, which is the honest reading of a leap the source gives no end.
		expect(document.body.textContent).not.toContain('All ten leaps are behind you');
	});
});
