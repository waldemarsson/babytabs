import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import UnreachableScreen from './UnreachableScreen.svelte';
import { en } from '#lib/i18n/locales/en.js';

const COPY = en.errorPage.unreachable;

/** Answers the reachability probe. `true` means the server is up. */
function stubServer(reachable: boolean | (() => boolean)) {
	const fetchMock = vi.fn(async () => {
		const ok = typeof reachable === 'function' ? reachable() : reachable;
		return new Response('', { status: ok ? 200 : 503 });
	});
	vi.stubGlobal('fetch', fetchMock);
	return fetchMock;
}

beforeEach(() => {
	sessionStorage.clear();
});

afterEach(() => {
	vi.unstubAllGlobals();
});

describe('UnreachableScreen', () => {
	it('explains the outage in words the user can act on, naming the VPN', async () => {
		stubServer(false);
		const screen = await render(UnreachableScreen, { reload: vi.fn() });

		await expect.element(screen.getByRole('heading', { level: 1 })).toHaveTextContent(COPY.title);
		await expect.element(screen.getByText(COPY.body)).toBeInTheDocument();
	});

	// AC8. The dictionary is the only source of user-facing text, so a missing key fails loudly
	// here rather than shipping an empty screen.
	it('takes every string from the dictionary', async () => {
		stubServer(false);
		await render(UnreachableScreen, { reload: vi.fn() });

		const rendered = document.querySelector('.unreachable')?.textContent ?? '';
		expect(rendered).toContain(COPY.title);
		expect(rendered).toContain(COPY.body);
		expect(rendered).toContain(COPY.retry);
	});

	it('reloads the document when Try again finds the server back', async () => {
		stubServer(true);
		const reload = vi.fn();
		const screen = await render(UnreachableScreen, { reload });

		await screen.getByRole('button', { name: COPY.retry }).click();

		await vi.waitFor(() => expect(reload).toHaveBeenCalledTimes(1));
	});

	// Reloading into the same dead end would throw away the one screen that explains what is wrong.
	it('stays put when Try again finds the server still down', async () => {
		stubServer(false);
		const reload = vi.fn();
		const screen = await render(UnreachableScreen, { reload });

		await screen.getByRole('button', { name: COPY.retry }).click();

		await expect.element(screen.getByRole('heading', { level: 1 })).toHaveTextContent(COPY.title);
		expect(reload).not.toHaveBeenCalled();
	});

	it('shows progress and blocks a second probe while one is in flight', async () => {
		let release: (value: Response) => void = () => {};
		vi.stubGlobal(
			'fetch',
			vi.fn(() => new Promise<Response>((resolve) => (release = resolve)))
		);
		const screen = await render(UnreachableScreen, { reload: vi.fn() });

		await screen.getByRole('button', { name: COPY.retry }).click();

		await expect.element(screen.getByText(COPY.retrying)).toBeInTheDocument();
		await expect.element(screen.getByRole('button', { name: COPY.retry })).toBeDisabled();

		release(new Response('', { status: 503 }));
	});

	// AC3: the phone-in-a-pocket case — nobody taps anything and the app still comes back.
	it('recovers on its own once the server answers, with no interaction', async () => {
		stubServer(true);
		const reload = vi.fn();
		await render(UnreachableScreen, { reload });

		await vi.waitFor(() => expect(reload).toHaveBeenCalledTimes(1), { timeout: 5000 });
	});

	// The guard that stops error -> probe succeeds -> reload -> same error from spinning.
	it('does not auto-reload twice, leaving the button as the way out', async () => {
		stubServer(true);
		const reload = vi.fn();

		const first = await render(UnreachableScreen, { reload });
		await vi.waitFor(() => expect(reload).toHaveBeenCalledTimes(1), { timeout: 5000 });
		first.unmount();

		// Stands in for the reload landing back on the same error: a fresh mount, same session.
		await render(UnreachableScreen, { reload });
		await new Promise((resolve) => setTimeout(resolve, 1500));

		expect(reload).toHaveBeenCalledTimes(1);
	});

	// Declining is not giving up: the watcher stays alive so recovery resumes on its own once the
	// guard window expires, rather than stranding the user against a working server.
	it('keeps watching after declining, instead of shutting the loop down', async () => {
		const fetchMock = stubServer(true);
		const reload = vi.fn();

		const first = await render(UnreachableScreen, { reload });
		await vi.waitFor(() => expect(reload).toHaveBeenCalledTimes(1), { timeout: 5000 });
		first.unmount();

		await render(UnreachableScreen, { reload });
		const afterDecline = fetchMock.mock.calls.length;
		await vi.waitFor(() => expect(fetchMock.mock.calls.length).toBeGreaterThan(afterDecline), {
			timeout: 5000
		});
	});

	it('still lets the user retry manually after the auto-reload guard has tripped', async () => {
		stubServer(true);
		const reload = vi.fn();

		const first = await render(UnreachableScreen, { reload });
		await vi.waitFor(() => expect(reload).toHaveBeenCalledTimes(1), { timeout: 5000 });
		first.unmount();

		const screen = await render(UnreachableScreen, { reload });
		await screen.getByRole('button', { name: COPY.retry }).click();

		await vi.waitFor(() => expect(reload).toHaveBeenCalledTimes(2));
	});

	it('stops probing once unmounted', async () => {
		const fetchMock = stubServer(false);
		const screen = await render(UnreachableScreen, { reload: vi.fn() });

		await vi.waitFor(() => expect(fetchMock.mock.calls.length).toBeGreaterThan(0), {
			timeout: 5000
		});
		screen.unmount();
		const afterUnmount = fetchMock.mock.calls.length;
		await new Promise((resolve) => setTimeout(resolve, 1500));

		expect(fetchMock.mock.calls.length).toBe(afterUnmount);
	});
});
