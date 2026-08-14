import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { createRawSnippet } from 'svelte';
import Layout from './+layout.svelte';
import { clearUnreachable, reportUnreachable } from '#lib/unreachable.svelte.js';
import { en } from '#lib/i18n/locales/en.js';

const CHILD_TEXT = 'today screen';

function children() {
	return createRawSnippet(() => ({ render: () => `<p>${CHILD_TEXT}</p>` }));
}

beforeEach(() => {
	clearUnreachable();
	sessionStorage.clear();
	vi.stubGlobal(
		'fetch',
		vi.fn(async () => new Response('', { status: 503 }))
	);
});

afterEach(() => {
	clearUnreachable();
	vi.unstubAllGlobals();
});

describe('root layout', () => {
	it('renders the app normally while the server is reachable', async () => {
		const screen = await render(Layout, { children: children() });

		await expect.element(screen.getByText(CHILD_TEXT)).toBeInTheDocument();
	});

	// The guards' only way to surface an outage: they run inside component lifecycle, where a
	// thrown error reaches no boundary.
	it('replaces the app with the recovery screen once a guard reports an outage', async () => {
		const screen = await render(Layout, { children: children() });

		reportUnreachable();

		await expect
			.element(screen.getByRole('heading', { level: 1 }))
			.toHaveTextContent(en.errorPage.unreachable.title);
		expect(document.body.textContent).not.toContain(CHILD_TEXT);
	});
});
