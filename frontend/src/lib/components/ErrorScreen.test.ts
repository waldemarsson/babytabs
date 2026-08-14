import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import ErrorScreen from './ErrorScreen.svelte';
import { en } from '#lib/i18n/locales/en.js';

const UNREACHABLE = en.errorPage.unreachable;
const GENERIC = en.errorPage.generic;

const goto = vi.hoisted(() => vi.fn());
vi.mock('$app/navigation', () => ({ goto }));
vi.mock('$app/paths', () => ({ resolve: (path: string) => path }));

interface ScreenProps {
	status: number;
	message: string;
	kind: 'unreachable' | 'generic';
	reload?: () => void;
}

/** Mirrors what `+error.svelte` passes from `page`. */
function props(overrides: Partial<ScreenProps> = {}): ScreenProps {
	return { status: 500, message: 'Internal Error', kind: 'generic', reload: vi.fn(), ...overrides };
}

function stubServer(reachable: boolean) {
	vi.stubGlobal(
		'fetch',
		vi.fn(async () => new Response('', { status: reachable ? 200 : 503 }))
	);
}

beforeEach(() => {
	sessionStorage.clear();
	vi.clearAllMocks();
});

afterEach(() => {
	vi.unstubAllGlobals();
});

describe('ErrorScreen', () => {
	// The reported symptom: a bare "500 / Internal Error" with no way out but force-quitting.
	it('replaces the bare status page with the outage screen when the server is unreachable', async () => {
		stubServer(false);
		const screen = await render(
			ErrorScreen,
			props({ kind: 'unreachable', message: 'Failed to fetch dynamically imported module' })
		);

		await expect
			.element(screen.getByRole('heading', { level: 1 }))
			.toHaveTextContent(UNREACHABLE.title);
	});

	it('shows the status and the real message for an application error', async () => {
		stubServer(true);
		const screen = await render(ErrorScreen, props({ status: 500, message: 'Baby not found' }));

		await expect
			.element(screen.getByRole('heading', { level: 1 }))
			.toHaveTextContent(GENERIC.title);
		await expect
			.element(screen.getByText(GENERIC.detail(500, 'Baby not found')))
			.toBeInTheDocument();
	});

	// Both directions of the override. `handleError` classifies by error wording, which is
	// engine-specific and will drift; the probe is what actually knows.
	it('overrides a generic guess when the probe finds the server unreachable', async () => {
		stubServer(false);
		const screen = await render(ErrorScreen, props({ kind: 'generic', message: 'Something odd' }));

		await expect
			.element(screen.getByRole('heading', { level: 1 }))
			.toHaveTextContent(UNREACHABLE.title);
	});

	it('overrides an unreachable guess when the probe finds the server up', async () => {
		stubServer(true);
		const screen = await render(
			ErrorScreen,
			props({ kind: 'unreachable', message: 'Load failed' })
		);

		await expect
			.element(screen.getByRole('heading', { level: 1 }))
			.toHaveTextContent(GENERIC.title);
	});

	it('reloads the document rather than navigating when Try again is pressed', async () => {
		stubServer(true);
		const reload = vi.fn();
		const screen = await render(ErrorScreen, props({ reload }));

		await screen.getByRole('button', { name: GENERIC.retry }).click();

		expect(reload).toHaveBeenCalledTimes(1);
		expect(goto).not.toHaveBeenCalled();
	});

	it('offers a way back to Today', async () => {
		stubServer(true);
		const screen = await render(ErrorScreen, props());

		await screen.getByRole('button', { name: GENERIC.backToToday }).click();

		expect(goto).toHaveBeenCalledWith('/');
	});

	// This component exists to catch failures, so it must not need anything to render itself.
	it('renders without waiting on the network', async () => {
		vi.stubGlobal(
			'fetch',
			vi.fn(() => new Promise<Response>(() => {}))
		);
		const screen = await render(ErrorScreen, props());

		await expect.element(screen.getByRole('heading', { level: 1 })).toBeInTheDocument();
	});

	// What `+error.svelte` substitutes when an error reaches the boundary without passing through
	// `hooks.client.ts`, and so carries no `kind` or message of its own.
	it('falls back to the generic screen for an unclassified error', async () => {
		stubServer(true);
		const screen = await render(ErrorScreen, props({ message: '', kind: 'generic' }));

		await expect
			.element(screen.getByRole('heading', { level: 1 }))
			.toHaveTextContent(GENERIC.title);
	});

	// `hooks.client.ts` returns '' for a thrown value with no message; the copy is the
	// dictionary's to supply, not the hook's.
	it('names the missing detail from the dictionary when the error carried no message', async () => {
		stubServer(true);
		const screen = await render(ErrorScreen, props({ status: 500, message: '' }));

		await expect
			.element(screen.getByText(GENERIC.detail(500, GENERIC.unknownError)))
			.toBeInTheDocument();
	});

	it('takes every string from the dictionary', async () => {
		stubServer(true);
		await render(ErrorScreen, props());

		const rendered = document.querySelector('.error')?.textContent ?? '';
		expect(rendered).toContain(GENERIC.title);
		expect(rendered).toContain(GENERIC.body);
		expect(rendered).toContain(GENERIC.retry);
		expect(rendered).toContain(GENERIC.backToToday);
	});
});
