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

/** 190 days puts a baby mid-catalogue in both timelines at once: the week-26 note is current
 *  (week 26 opens on day 182, week 28 on day 196) and leap 5 is running (182–203). */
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
					trackDevelopment: true,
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

describe('development overview', () => {
	it('lists the week notes and the ten leaps on one screen', async () => {
		stubApi({});
		const screen = await render(Page);

		// A leap and a note from either end of the merged list.
		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();
		await expect.element(screen.getByText('Systems')).toBeInTheDocument();
		await expect.element(screen.getByText('The first days')).toBeInTheDocument();
		await expect.element(screen.getByText('Month 24')).toBeInTheDocument();
	});

	it('expands the note that is current and collapses the rest to one line', async () => {
		stubApi({ birthDate: birthDateDaysAgo(190) });
		const screen = await render(Page);

		// Week 26 is current at day 190, so its body is on screen…
		await expect.element(screen.getByText('Half a year')).toBeInTheDocument();
		await expect.element(screen.getByText(/Around six months many babies sit/)).toBeInTheDocument();

		// …while a neighbouring entry is a name and an age, and nothing more.
		await expect.element(screen.getByText('Sitting steadier')).toBeInTheDocument();
		expect(document.body.textContent).not.toContain('Sitting starts holding without hands');
	});

	it('shows the running leap alongside the current note rather than in its own screen', async () => {
		// Day 190: leap 5 runs 182–203, so both the note and the leap are current at once.
		stubApi({ birthDate: birthDateDaysAgo(190) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Half a year')).toBeInTheDocument();
		await expect.element(screen.getByText('Happening now')).toBeInTheDocument();
		await expect.element(screen.getByText('Relationships')).toBeInTheDocument();
	});

	it('groups the timeline into now, coming up and earlier', async () => {
		stubApi({ birthDate: birthDateDaysAgo(190) });
		const screen = await render(Page);

		// By role: "Coming up" is also a leap's status, so plain text matching is ambiguous here.
		await expect.element(screen.getByRole('heading', { name: 'Now' })).toBeInTheDocument();
		await expect.element(screen.getByRole('heading', { name: 'Coming up' })).toBeInTheDocument();
		await expect.element(screen.getByRole('heading', { name: 'Earlier' })).toBeInTheDocument();
	});

	it('says up front that it is a guide, not a checklist', async () => {
		stubApi({});
		const screen = await render(Page);

		await expect.element(screen.getByText(/guide, not a checklist/)).toBeInTheDocument();
	});

	// The timeline is counted from the due date, so a birth-date one is knowingly approximate for a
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

	it("keeps each leap's fuller account behind a read-more disclosure", async () => {
		// A newborn, so nothing is running and leap 1 is the first row carrying a disclosure.
		stubApi({ birthDate: birthDateDaysAgo(0) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();

		const detail = document.querySelector('details.row-detail');
		expect(detail).not.toBeNull();
		expect((detail as HTMLDetailsElement).open).toBe(false);
		expect(detail!.textContent).toContain('the world stops being a blur');
	});

	// The credit is careful about what it credits: the sources set the key ages, and the weeks
	// between them are the app's own reading. Both halves have to be on screen.
	it('credits the two Swedish sources and claims the weeks between them', async () => {
		stubApi({});
		const screen = await render(Page);

		await expect.element(screen.getByText(/Rikshandboken/)).toBeInTheDocument();
		await expect.element(screen.getByText(/1177/)).toBeInTheDocument();
		await expect.element(screen.getByText(/between those ages is our own/)).toBeInTheDocument();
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

	// Marking left Today with the merge, so this screen is now the only place it happens.
	it('records a mark when a leap is marked as started', async () => {
		const put = stubApi({ birthDate: birthDateDaysAgo(0) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Leap 1', { exact: true })).toBeInTheDocument();
		const buttons = screen.getByRole('button', { name: 'Mark as started' });
		await buttons.first().click();

		expect(put[0]).toEqual({ leapNumber: 1, mark: 'inProgress' });
	});

	it('completes a leap already marked in progress', async () => {
		const put = stubApi({
			birthDate: birthDateDaysAgo(190),
			marks: [
				{ leapNumber: 5, mark: 'inProgress', markedAt: '2026-01-01T00:00:00Z', markedByName: 'Ada' }
			]
		});
		const screen = await render(Page);

		await expect.element(screen.getByText('In progress')).toBeInTheDocument();
		await screen.getByRole('button', { name: 'Mark as done' }).first().click();

		expect(put[0]).toEqual({ leapNumber: 5, mark: 'completed' });
	});

	// A baby past the last anchor gets a finished list rather than a screen that looks broken.
	it('closes the list once every note is behind and nothing is running', async () => {
		stubApi({
			birthDate: birthDateDaysAgo(4000),
			// Leap 10 has no computed end and closes only by a mark, so it has to be marked before
			// anything can honestly be called finished.
			marks: [
				{ leapNumber: 10, mark: 'completed', markedAt: '2026-01-01T00:00:00Z', markedByName: 'Ada' }
			]
		});
		const screen = await render(Page);

		await expect.element(screen.getByText('Past the last note')).toBeInTheDocument();
		await expect.element(screen.getByText('Two years old')).toBeInTheDocument();
	});

	// The other half of the same rule: "past the last note" above a populated Now section would be
	// two true statements that read as a contradiction.
	it('stays open while an unmarked leap is still running', async () => {
		stubApi({ birthDate: birthDateDaysAgo(4000) });
		const screen = await render(Page);

		await expect.element(screen.getByText('Two years old')).toBeInTheDocument();
		await expect.element(screen.getByRole('heading', { name: 'Now' })).toBeInTheDocument();
		expect(document.body.textContent).not.toContain('Past the last note');
	});

	it('has nothing current for a baby born ahead of its due date', async () => {
		// A due date three weeks out: the origin is in the future, so no note has opened yet.
		const inThreeWeeks = new Date();
		inThreeWeeks.setUTCDate(inThreeWeeks.getUTCDate() + 21);
		stubApi({ birthDate: birthDateDaysAgo(0), dueDate: inThreeWeeks.toISOString().slice(0, 10) });
		const screen = await render(Page);

		await expect.element(screen.getByRole('heading', { name: 'Coming up' })).toBeInTheDocument();
		// No current entry means no expanded note card and no "Now" section at all.
		expect(document.querySelector('.note-card')).toBeNull();
		expect(document.querySelector('.rows')).not.toBeNull();
	});
});
