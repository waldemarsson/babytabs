import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { userEvent } from 'vitest/browser';
import { invalidateAntiforgeryToken, invalidateMeCache } from '#lib/auth.js';
import { getLocale, setLocale } from '#lib/i18n/state.svelte.js';
import Page from './+page.svelte';

const goto = vi.hoisted(() => vi.fn());
vi.mock('$app/navigation', () => ({ goto }));

function jsonResponse(body: unknown, status = 200): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: { 'Content-Type': 'application/json' }
	});
}

function me(language: string) {
	return {
		id: 'u1',
		email: 'ada@example.com',
		name: 'Ada',
		language,
		household: { id: 'h1', memberCount: 2, babyCount: 1 }
	};
}

/** Stubs the three endpoints this screen touches: the guard's `GET /auth/me`, the antiforgery
 *  token `csrfFetch` fetches before any mutation, and the `PATCH /auth/me` that Save issues.
 *  `saved` is what the PATCH echoes back — the value the app adopts as the active locale. */
function stubApi(stored: string, saved = stored) {
	const patched: { language: string }[] = [];
	const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
		const url = String(input);
		if (url.endsWith('/auth/antiforgery')) {
			return jsonResponse({ token: 'tok-1' });
		}
		if (url.endsWith('/auth/me') && init?.method === 'PATCH') {
			const body = JSON.parse(String(init.body)) as { name: string; language: string };
			patched.push({ language: body.language });
			return jsonResponse({ ...me(saved), name: body.name });
		}
		if (url.endsWith('/auth/me')) {
			return jsonResponse(me(stored));
		}
		throw new Error(`Unexpected fetch: ${init?.method ?? 'GET'} ${url}`);
	});
	vi.stubGlobal('fetch', fetchMock);
	return patched;
}

beforeEach(() => {
	// Both caches are module-level and outlive a test, so a stale `me` would leak into the next one.
	invalidateMeCache();
	invalidateAntiforgeryToken();
});

afterEach(() => {
	vi.unstubAllGlobals();
	goto.mockClear();
	setLocale('en');
});

describe('account screen language picker', () => {
	it('names each language in itself, and carries the locale code as the option value', async () => {
		stubApi('en');
		const screen = await render(Page);

		const select = screen.getByLabelText('Language');
		await expect.element(select).toBeInTheDocument();

		const options = [...(select.element() as HTMLSelectElement).options];
		expect(options.map((option) => option.textContent?.trim())).toEqual(['English', 'Svenska']);
		expect(options.map((option) => option.value)).toEqual(['en', 'sv']);
	});

	// The whole feature, end to end: pick Swedish, save, and the screen you are still standing on
	// is in Swedish — no reload, and without this screen setting the locale itself (`updateMe`
	// adopts it off the response).
	it('switches the live UI when Swedish is saved', async () => {
		const patched = stubApi('en', 'sv');
		const screen = await render(Page);

		await expect.element(screen.getByText('Account')).toBeInTheDocument();

		await userEvent.selectOptions(screen.getByLabelText('Language'), 'sv');
		await screen.getByRole('button', { name: 'Save changes' }).click();

		await expect.element(screen.getByText('Konto')).toBeInTheDocument();
		await expect
			.element(screen.getByRole('button', { name: 'Spara ändringar' }))
			.toBeInTheDocument();
		expect(patched).toEqual([{ language: 'sv' }]);
		expect(getLocale()).toBe('sv');
	});

	// The mirror case, and the one that protects existing accounts: `en` is stored, so `en` is what
	// renders and what the picker preselects — the app's Swedish default does not override it.
	it('renders in the stored language and preselects it', async () => {
		setLocale('sv');
		stubApi('en');
		const screen = await render(Page);

		await expect.element(screen.getByText('Account')).toBeInTheDocument();
		await expect.element(screen.getByLabelText('Language')).toHaveValue('en');
	});

	it('renders in Swedish for an account that stored sv', async () => {
		stubApi('sv');
		const screen = await render(Page);

		await expect.element(screen.getByText('Konto')).toBeInTheDocument();
		await expect.element(screen.getByLabelText('Språk')).toHaveValue('sv');
	});
});
