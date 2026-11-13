import { describe, expect, it } from 'vitest';
import { render } from 'vitest-browser-svelte';
import ChartsTabs from './ChartsTabs.svelte';

describe('ChartsTabs', () => {
	it('renders Weight, Breastfeeding and Sleep links to their Charts routes', async () => {
		const screen = await render(ChartsTabs, { active: 'weight' });

		await expect
			.element(screen.getByRole('link', { name: 'Weight' }))
			.toHaveAttribute('href', '/charts/weight');
		await expect
			.element(screen.getByRole('link', { name: 'Breastfeeding' }))
			.toHaveAttribute('href', '/charts/breastfeeding');
		await expect
			.element(screen.getByRole('link', { name: 'Sleep' }))
			.toHaveAttribute('href', '/charts/sleep');
	});

	it.each([
		['weight', 'Weight'],
		['breastfeeding', 'Breastfeeding'],
		['sleep', 'Sleep']
	] as const)('marks only the %s tab as the current page', async (active, label) => {
		const screen = await render(ChartsTabs, { active });

		await expect
			.element(screen.getByRole('link', { name: label }))
			.toHaveAttribute('aria-current', 'page');
		const currentLinks = [...document.querySelectorAll('[aria-current="page"]')];
		expect(currentLinks).toHaveLength(1);
	});

	it('keeps all three tabs within a 320px-wide container', async () => {
		document.body.style.width = '320px';
		try {
			await render(ChartsTabs, { active: 'weight' });

			const tabs = document.querySelector<HTMLElement>('.tabs');
			if (!tabs) throw new Error('no tab list rendered');
			expect(tabs.scrollWidth).toBeLessThanOrEqual(tabs.clientWidth);
		} finally {
			document.body.style.width = '';
		}
	});
});
