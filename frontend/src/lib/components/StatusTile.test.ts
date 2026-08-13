import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { createRawSnippet } from 'svelte';
import StatusTile from './StatusTile.svelte';

/** `icon` is a required `Snippet` prop, so every render needs one — the shape of the glyph is
 *  irrelevant to these tests. */
function icon() {
	return createRawSnippet(() => ({ render: () => '<svg></svg>' }));
}

interface TileProps {
	label: string;
	value: string;
	meta?: string;
	icon: ReturnType<typeof icon>;
	onclick?: () => void;
	primary?: boolean;
	disabled?: boolean;
	pending?: boolean;
	warning?: string;
}

function props(overrides: Partial<TileProps> = {}): TileProps {
	return {
		label: 'Vitamin D',
		value: 'Not given',
		icon: icon(),
		...overrides
	};
}

function tile(): HTMLElement {
	const el = document.querySelector<HTMLElement>('.status-tile');
	if (!el) throw new Error('no .status-tile rendered');
	return el;
}

describe('StatusTile warning', () => {
	const CUE = 'Vitamin D not given — Stockholm afternoon.';

	it('exposes the cue sentence in the accessible name when set', async () => {
		const screen = await render(StatusTile, props({ onclick: () => {}, warning: CUE }));

		await expect.element(screen.getByRole('button', { name: CUE })).toBeInTheDocument();
	});

	it('exposes no sr-only cue when warning is unset', async () => {
		await render(StatusTile, props({ onclick: () => {} }));

		expect(document.querySelector('.sr-only')).toBeNull();
	});

	it('applies the warning skin to the button branch, alongside a real onclick', async () => {
		const onclick = vi.fn();
		await render(StatusTile, props({ onclick, warning: CUE }));

		const button = tile();
		expect(button.tagName).toBe('BUTTON');
		expect(button.classList.contains('warning')).toBe(true);

		button.dispatchEvent(new MouseEvent('click', { bubbles: true }));
		expect(onclick).toHaveBeenCalledTimes(1);
	});

	it('applies the warning skin to the inert div branch, which stays non-tappable', async () => {
		await render(StatusTile, props({ warning: CUE }));

		const el = tile();
		expect(el.tagName).toBe('DIV');
		expect(el.classList.contains('warning')).toBe(true);
	});

	it('coexists with pending — the spinner and the skin both render', async () => {
		await render(StatusTile, props({ onclick: () => {}, warning: CUE, pending: true }));

		const el = tile();
		expect(el.classList.contains('warning')).toBe(true);
		expect(el.classList.contains('pending')).toBe(true);
		expect(el.querySelector('.spinner')).not.toBeNull();
	});
});

describe('StatusTile primary', () => {
	// The two branches carry overlapping conditional classes, and the inert one is the easier
	// place to drop a skin by accident, so both are asserted rather than just the tappable one.
	it.each([
		['button branch', { onclick: () => {} }, 'BUTTON'],
		['inert div branch', {}, 'DIV']
	])('applies the primary skin on the %s', async (_name, extra, tagName) => {
		await render(StatusTile, props({ ...extra, primary: true }));

		const el = tile();
		expect(el.tagName).toBe(tagName);
		expect(el.classList.contains('primary')).toBe(true);
	});

	it('leaves the primary skin off when the flag is unset', async () => {
		await render(StatusTile, props({ onclick: () => {} }));

		expect(tile().classList.contains('primary')).toBe(false);
	});
});
