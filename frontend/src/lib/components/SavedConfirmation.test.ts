import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import SavedConfirmation from './SavedConfirmation.svelte';

const base = {
	accentColor: '#8fb8a8',
	tintBackground: 'rgba(143,184,168,0.18)',
	title: 'Feed saved',
	subtitle: '90 ml logged',
	onBackToToday: () => {}
};

describe('SavedConfirmation', () => {
	it('falls back to the shared "Back to Today" label', async () => {
		// `backLabel ?? t().common.backToToday` — the fallback reaches into the dictionary, so this
		// also proves i18n resolves inside a component under the browser project.
		const screen = await render(SavedConfirmation, { ...base });

		await expect.element(screen.getByRole('button', { name: 'Back to Today' })).toBeInTheDocument();
	});

	it('prefers an explicit backLabel, for screens that return somewhere else', async () => {
		const screen = await render(SavedConfirmation, { ...base, backLabel: 'Back to Growth' });

		await expect
			.element(screen.getByRole('button', { name: 'Back to Growth' }))
			.toBeInTheDocument();
		expect(screen.getByRole('button', { name: 'Back to Today' }).elements()).toHaveLength(0);
	});

	it('renders only the primary action when no secondaryAction is passed', async () => {
		const screen = await render(SavedConfirmation, { ...base });

		expect(screen.getByRole('button').elements()).toHaveLength(1);
	});

	it('renders the secondary action alongside the primary one', async () => {
		const onclick = vi.fn();
		const screen = await render(SavedConfirmation, {
			...base,
			secondaryAction: { label: 'Log another', onclick }
		});

		expect(screen.getByRole('button').elements()).toHaveLength(2);

		await screen.getByRole('button', { name: 'Log another' }).click();

		expect(onclick).toHaveBeenCalledTimes(1);
	});

	it('calls onBackToToday when the primary action is tapped', async () => {
		const onBackToToday = vi.fn();
		const screen = await render(SavedConfirmation, { ...base, onBackToToday });

		await screen.getByRole('button', { name: 'Back to Today' }).click();

		expect(onBackToToday).toHaveBeenCalledTimes(1);
	});
});
