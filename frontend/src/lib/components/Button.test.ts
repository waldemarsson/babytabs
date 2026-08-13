import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { createRawSnippet } from 'svelte';
import Button from './Button.svelte';

/** `children` is a required `Snippet` prop, so every render needs one. `createRawSnippet` is the
 *  programmatic equivalent of a `{#snippet}` block — the only way to hand a component a snippet
 *  from a `.ts` test without adding a wrapper `.svelte` fixture for each case. */
function label(text: string) {
	return createRawSnippet(() => ({ render: () => `<span>${text}</span>` }));
}

describe('Button', () => {
	it('renders its children snippet as the label', async () => {
		const screen = await render(Button, { children: label('Save') });

		await expect.element(screen.getByRole('button')).toHaveTextContent('Save');
	});

	describe('pending', () => {
		it('disables the button, so a double-tap cannot fire the action twice', async () => {
			const screen = await render(Button, { pending: true, children: label('Save') });

			await expect.element(screen.getByRole('button')).toBeDisabled();
		});

		it('keeps the label in the accessibility tree while hiding it visually', async () => {
			// The spinner replaces the label *visually* only — a screen reader still needs to know
			// which button is busy, so the text stays in the DOM under `sr-only` rather than being
			// swapped out for the spinner.
			const screen = await render(Button, { pending: true, children: label('Save') });

			await expect.element(screen.getByRole('button')).toHaveTextContent('Save');
			// "Hidden visually" is carried by the class alone — without it the label and the
			// spinner would render on top of each other.
			expect(document.querySelector('.sr-only')?.textContent).toContain('Save');
		});

		it('leaves the label visible when the button is idle', async () => {
			await render(Button, { children: label('Save') });

			expect(document.querySelector('.sr-only')).toBeNull();
		});
	});

	describe('fullWidth', () => {
		// The default is derived from `variant`, not a constant — primary/danger are the
		// form-submit shapes that span the screen, text variants sit inline. A regression here is
		// invisible to `check` and `lint`: both spellings type fine.
		it.each([
			['primary', true],
			['danger', true],
			['text', false],
			['text-muted', false]
		] as const)('defaults to %s → full-width %s', async (variant, expected) => {
			const screen = await render(Button, { variant, children: label('Go') });
			const button = screen.getByRole('button');

			if (expected) {
				await expect.element(button).toHaveClass('full-width');
			} else {
				await expect.element(button).not.toHaveClass('full-width');
			}
		});

		it('lets a caller override the variant default', async () => {
			const screen = await render(Button, {
				variant: 'danger',
				fullWidth: false,
				children: label('Remove')
			});

			await expect.element(screen.getByRole('button')).not.toHaveClass('full-width');
		});
	});

	it('fires onclick when enabled', async () => {
		const onclick = vi.fn();
		const screen = await render(Button, { onclick, children: label('Save') });

		await screen.getByRole('button').click();

		expect(onclick).toHaveBeenCalledTimes(1);
	});
});
