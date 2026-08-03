import { afterEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import PageHeader from './PageHeader.svelte';

afterEach(() => {
	document.body.style.width = '';
});

describe('PageHeader', () => {
	it('renders its title as the sole page heading', async () => {
		const screen = await render(PageHeader, { title: 'Settings', onback: vi.fn() });

		await expect.element(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Settings');
		expect(document.querySelectorAll('h1')).toHaveLength(1);
	});

	it('uses the localized back label, invokes its callback, and accepts keyboard focus', async () => {
		const onback = vi.fn();
		const screen = await render(PageHeader, { title: 'Settings', onback });
		const back = screen.getByRole('button', { name: 'Back' });

		await back.click();
		await back.element().focus();

		expect(onback).toHaveBeenCalledTimes(1);
		await expect.element(back).toHaveFocus();
	});

	it('does not render context when omitted', async () => {
		await render(PageHeader, { title: 'Settings', onback: vi.fn() });

		expect(document.querySelector('.context')).toBeNull();
	});

	it('renders context when supplied', async () => {
		const screen = await render(PageHeader, {
			props: { title: 'Log feed', context: 'Now with Noah', onback: vi.fn() }
		});

		await expect.element(screen.getByText('Now with Noah')).toBeVisible();
	});

	it('keeps the back target at least 44 CSS pixels in both dimensions', async () => {
		const screen = await render(PageHeader, { title: 'Settings', onback: vi.fn() });
		const back = screen.getByRole('button', { name: 'Back' });
		const bounds = back.element().getBoundingClientRect();

		expect(bounds.width).toBeGreaterThanOrEqual(44);
		expect(bounds.height).toBeGreaterThanOrEqual(44);
	});

	it('moves competing context below the title at 320px without horizontal overflow', async () => {
		document.body.style.width = '320px';
		const screen = await render(PageHeader, {
			props: {
				title: 'A very long localized page title',
				context: 'Now with Alexandria-Cassandra',
				onback: vi.fn()
			}
		});
		const title = screen.getByRole('heading', { level: 1 });
		const context = screen.getByText('Now with Alexandria-Cassandra');
		const header = document.querySelector<HTMLElement>('.page-header');
		const titleBounds = title.element().getBoundingClientRect();
		const contextBounds = context.element().getBoundingClientRect();

		expect(contextBounds.y).toBeGreaterThan(titleBounds.y);
		expect(contextBounds.x).toBeCloseTo(titleBounds.x, 0);
		expect(header?.scrollWidth).toBeLessThanOrEqual(header?.clientWidth ?? 0);
	});
});
