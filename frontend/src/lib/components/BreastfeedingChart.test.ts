import { describe, expect, it } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { page } from 'vitest/browser';
import { tick } from 'svelte';
import BreastfeedingChart from './BreastfeedingChart.svelte';
import type { BreastfeedingDay } from '#lib/breastfeeding-chart.js';
import { formatDuration } from '#lib/format.js';

function day(date: string, totalMinutes: number): BreastfeedingDay {
	return { date, totalMinutes };
}

const SEVEN_DAYS: BreastfeedingDay[] = [
	day('2026-07-01', 0),
	day('2026-07-02', 15),
	day('2026-07-03', 0),
	day('2026-07-04', 90),
	day('2026-07-05', 0),
	day('2026-07-06', 0),
	day('2026-07-07', 20)
];

function hitRects(): HTMLElement[] {
	return [...document.querySelectorAll<HTMLElement>('.hit')];
}

/** The `.hit` element (see `BreastfeedingChart.svelte`) carrying a given accessible name — plain
 *  attribute lookup rather than `getByRole`, since several `.hit` elements deliberately share the
 *  same `cell` role (see below), so `getByRole` alone couldn't disambiguate between them. */
function hitByLabel(label: string): HTMLElement {
	const element = hitRects().find((el) => el.getAttribute('aria-label') === label);
	if (!element) throw new Error(`no bar target labeled "${label}"`);
	return element;
}

function detailText(): string {
	const element = document.querySelector<HTMLElement>('.detail');
	if (!element) throw new Error('no .detail element rendered');
	return element.textContent ?? '';
}

describe('BreastfeedingChart', () => {
	it('renders one focusable/hoverable bar target per day', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		expect(hitRects()).toHaveLength(7);
	});

	it('gives each bar target a non-actionable `cell` role (not `button`), since it only reveals a detail on hover/focus rather than performing an action', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		for (const hit of hitRects()) {
			expect(hit.getAttribute('role')).toBe('cell');
			expect(hit.getAttribute('tabindex')).toBe('0');
		}
	});

	it('nests the bar targets in a `table`/`row` group, matching one read-only row of daily data', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		await expect.element(page.getByRole('table')).toBeInTheDocument();
		await expect.element(page.getByRole('row')).toBeInTheDocument();
	});

	it('exposes an accessible name on the chart itself', async () => {
		const screen = await render(BreastfeedingChart, { days: SEVEN_DAYS });

		await expect
			.element(screen.getByRole('img', { name: 'Breastfeeding minutes per day' }))
			.toBeInTheDocument();
	});

	it('gives every bar an accessible name carrying its date and formatted duration, even a zero day', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		const labels = hitRects().map((el) => el.getAttribute('aria-label'));
		expect(labels).toEqual([
			`Jul 1: ${formatDuration(0)}`,
			`Jul 2: ${formatDuration(15 * 60_000)}`,
			`Jul 3: ${formatDuration(0)}`,
			`Jul 4: ${formatDuration(90 * 60_000)}`,
			`Jul 5: ${formatDuration(0)}`,
			`Jul 6: ${formatDuration(0)}`,
			`Jul 7: ${formatDuration(20 * 60_000)}`
		]);
	});

	it('shows no visible detail before any bar is hovered or focused', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		expect(detailText()).toBe('');
	});

	it('reveals the hovered bar\u2019s detail, and clears it again on pointer-out', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		const label = `Jul 4: ${formatDuration(90 * 60_000)}`;
		const target = page.elementLocator(hitByLabel(label));
		await target.hover();
		expect(detailText()).toBe(label);

		await target.unhover();
		expect(detailText()).toBe('');
	});

	it('reveals the focused bar\u2019s detail, and clears it again on blur', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		const label = `Jul 2: ${formatDuration(15 * 60_000)}`;
		const target = hitByLabel(label);
		target.focus();
		await tick();
		expect(detailText()).toBe(label);

		target.blur();
		await tick();
		expect(detailText()).toBe('');
	});

	it('reveals a zero day\u2019s detail on focus too, since its bar has no visual height to hover', async () => {
		await render(BreastfeedingChart, { days: SEVEN_DAYS });

		const label = `Jul 1: ${formatDuration(0)}`;
		const target = hitByLabel(label);
		target.focus();
		await tick();

		expect(detailText()).toBe(label);
	});

	it('renders nothing for an empty range, so the caller can show its own empty state', async () => {
		await render(BreastfeedingChart, { days: [] });

		expect(hitRects()).toHaveLength(0);
		expect(document.querySelector('.chart-wrapper')).toBeNull();
	});

	// 320px, not 360: a card hosting this chart (see the Growth route's `.chart-card`) carries
	// 16px of padding on each side, so 320px is the content width the chart actually gets on the
	// narrowest phone the design targets — see 05-code-quality.md. The chart itself owns no side
	// padding, so it must not overflow the bare 320px it's given here.
	it('fits inside a 320px-wide container without overflowing it', async () => {
		document.body.style.width = '320px';
		try {
			await render(BreastfeedingChart, { days: SEVEN_DAYS });

			const svg = document.querySelector('svg');
			if (!svg) throw new Error('no chart svg rendered');

			expect(svg.getBoundingClientRect().width).toBeLessThanOrEqual(320);
		} finally {
			document.body.style.width = '';
		}
	});

	it('keeps complete minute labels and every seven-day date label inside a 320px-wide chart', async () => {
		document.body.style.width = '320px';
		try {
			await render(BreastfeedingChart, { days: SEVEN_DAYS });

			const svg = document.querySelector<SVGSVGElement>('svg');
			if (!svg) throw new Error('no chart svg rendered');
			const svgBounds = svg.getBoundingClientRect();

			const yLabels = [...svg.querySelectorAll<SVGTextElement>('.y-label')];
			expect(yLabels.length).toBeGreaterThan(0);
			for (const label of yLabels) {
				const bounds = label.getBoundingClientRect();
				expect(bounds.left).toBeGreaterThanOrEqual(svgBounds.left);
				expect(bounds.right).toBeLessThanOrEqual(svgBounds.right);
			}

			const xLabels = [...svg.querySelectorAll<SVGTextElement>('.x-label')];
			expect(xLabels.map((label) => label.textContent)).toEqual([
				'Jul 1',
				'Jul 2',
				'Jul 3',
				'Jul 4',
				'Jul 5',
				'Jul 6',
				'Jul 7'
			]);
			for (const label of xLabels) {
				const bounds = label.getBoundingClientRect();
				expect(bounds.left).toBeGreaterThanOrEqual(svgBounds.left);
				expect(bounds.right).toBeLessThanOrEqual(svgBounds.right);
			}
		} finally {
			document.body.style.width = '';
		}
	});
});
