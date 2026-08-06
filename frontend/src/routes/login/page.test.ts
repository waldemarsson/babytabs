import { describe, expect, it, vi, afterEach } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { userEvent } from 'vitest/browser';
import Page from './+page.svelte';

const goto = vi.hoisted(() => vi.fn());
vi.mock('$app/navigation', () => ({ goto }));

function jsonResponse(body: unknown, status = 200): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: { 'Content-Type': 'application/json' }
	});
}

const onboardedMe = {
	id: 'u1',
	email: 'ada@example.com',
	name: 'Ada',
	language: 'en',
	household: { id: 'h1', memberCount: 2, babyCount: 1 }
};

/** Stubs fetch per endpoint so a test only spells out the responses it cares about. */
function stubApi(handlers: {
	requestCode?: () => Response;
	verify?: () => Response;
}): ReturnType<typeof vi.fn> {
	const fetchMock = vi.fn((input: RequestInfo | URL, init?: RequestInit) => {
		const url = String(input);
		if (url.endsWith('/auth/request-code')) {
			return Promise.resolve((handlers.requestCode ?? (() => jsonResponse({})))());
		}
		if (url.endsWith('/auth/verify')) {
			return Promise.resolve((handlers.verify ?? (() => jsonResponse(onboardedMe)))());
		}
		throw new Error(`Unexpected fetch: ${init?.method ?? 'GET'} ${url}`);
	});

	vi.stubGlobal('fetch', fetchMock);
	return fetchMock;
}

async function submitEmail(screen: Awaited<ReturnType<typeof render>>, email = 'ada@example.com') {
	await userEvent.fill(screen.getByLabelText('Email'), email);
	await screen.getByRole('button', { name: 'Send code' }).click();
}

afterEach(() => {
	vi.unstubAllGlobals();
	goto.mockClear();
});

describe('login page', () => {
	it('advances to the code step and names the address the code went to', async () => {
		stubApi({});
		const screen = await render(Page);

		await submitEmail(screen);

		await expect.element(screen.getByText('Check your email')).toBeInTheDocument();
		await expect.element(screen.getByText('ada@example.com')).toBeInTheDocument();
		await expect.element(screen.getByLabelText('Code')).toBeInTheDocument();
	});

	it('stays on the email step when sending fails', async () => {
		// A user advanced to the code step after a failed send would wait forever for a code that
		// was never sent — the failure has to be visible where it can be retried. The message is
		// ours, not the API's ProblemDetails title, which is an untranslated backend literal.
		stubApi({
			requestCode: () => jsonResponse({ title: 'The login code could not be sent.' }, 502)
		});
		const screen = await render(Page);

		await submitEmail(screen);

		await expect
			.element(screen.getByRole('alert'))
			.toHaveTextContent("We couldn't send the code right now.");
		await expect.element(screen.getByRole('button', { name: 'Send code' })).toBeInTheDocument();
	});

	it('signs in and routes to the app when the code is accepted', async () => {
		stubApi({});
		const screen = await render(Page);
		await submitEmail(screen);

		await userEvent.fill(screen.getByLabelText('Code'), '432918');
		await screen.getByRole('button', { name: 'Sign in' }).click();

		expect(goto).toHaveBeenCalledWith('/');
	});

	it('routes an unonboarded user to onboarding rather than the app', async () => {
		stubApi({ verify: () => jsonResponse({ ...onboardedMe, name: null }) });
		const screen = await render(Page);
		await submitEmail(screen);

		await userEvent.fill(screen.getByLabelText('Code'), '432918');
		await screen.getByRole('button', { name: 'Sign in' }).click();

		expect(goto).toHaveBeenCalledWith('/onboarding');
	});

	it('keeps the user on the code step when the code is rejected', async () => {
		stubApi({ verify: () => jsonResponse({ title: 'Unauthorized' }, 401) });
		const screen = await render(Page);
		await submitEmail(screen);

		await userEvent.fill(screen.getByLabelText('Code'), '000000');
		await screen.getByRole('button', { name: 'Sign in' }).click();

		await expect.element(screen.getByRole('alert')).toHaveTextContent('invalid or has expired');
		await expect.element(screen.getByLabelText('Code')).toBeInTheDocument();
		expect(goto).not.toHaveBeenCalled();
	});

	it('says the previous code stopped working after resending', async () => {
		// Requesting a new code invalidates the old one, so two codes sit in the mailbox and only
		// the newer works. Without this the user reaches for whichever they see first.
		stubApi({});
		const screen = await render(Page);
		await submitEmail(screen);

		await screen.getByRole('button', { name: 'Send a new code' }).click();

		await expect
			.element(screen.getByRole('status'))
			.toHaveTextContent('The previous one no longer works.');
		await expect.element(screen.getByLabelText('Code')).toBeInTheDocument();
	});

	it('returns to a cleared email step on "use a different email"', async () => {
		stubApi({});
		const screen = await render(Page);
		await submitEmail(screen);

		await screen.getByRole('button', { name: 'Use a different email' }).click();

		await expect.element(screen.getByText('Sign in to BabyTabs')).toBeInTheDocument();
		await expect.element(screen.getByLabelText('Email')).toHaveValue('');
	});

	it('raises a numeric keypad and offers the emailed code to autofill', async () => {
		// autocomplete="one-time-code" is what lets iOS surface the code above the keyboard; the
		// whole point of the switch away from links is that the user types it on this device.
		stubApi({});
		const screen = await render(Page);
		await submitEmail(screen);

		const code = screen.getByLabelText('Code');
		await expect.element(code).toHaveAttribute('inputmode', 'numeric');
		await expect.element(code).toHaveAttribute('autocomplete', 'one-time-code');
	});

	it('strips formatting a user pastes in with the code', async () => {
		// The field deliberately carries no maxlength: capping it at six would let the browser
		// truncate a pasted "432 918" to "432 91" before anything could normalise it, turning a
		// correct code into a failed attempt out of the five a code allows.
		const fetchMock = stubApi({});
		const screen = await render(Page);
		await submitEmail(screen);

		await userEvent.fill(screen.getByLabelText('Code'), '432 918');
		await screen.getByRole('button', { name: 'Sign in' }).click();

		const verifyCall = fetchMock.mock.calls.find(([url]) => String(url).endsWith('/auth/verify'));
		expect(JSON.parse(String(verifyCall![1]?.body))).toMatchObject({ code: '432918' });
		expect(goto).toHaveBeenCalledWith('/');
	});

	it('never renders a link or a code anywhere on either step', async () => {
		stubApi({});
		const screen = await render(Page);

		await expect.element(screen.getByRole('link').first()).not.toBeInTheDocument();
		await submitEmail(screen);
		await expect.element(screen.getByRole('link').first()).not.toBeInTheDocument();
	});
});
