import { describe, expect, it } from 'vitest';
import { render } from 'vitest-browser-svelte';
import { page } from 'vitest/browser';
import { tick } from 'svelte';
import DailyDurationChart from './DailyDurationChart.svelte';
import type { DailyDurationDay } from '#lib/daily-duration-chart.js';
import { formatDuration, formatHourAxisLabel } from '#lib/format.js';
import { t } from '#lib/i18n/state.svelte.js';

function day(date: string, totalMinutes: number): DailyDurationDay {
	return { date, totalMinutes };
}

/** The props the breastfeeding Charts tab passes (see `routes/charts/breastfeeding/+page.svelte`) —
 *  the assertions below pin that tab's output, which the shared chart must not change. */
function breastfeeding(days: DailyDurationDay[]) {
	return {
		days,
		ariaLabel: t().charts.breastfeeding.chartAriaLabel,
		formatBarDetail: (date: string, minutes: number) =>
			t().charts.breastfeeding.barDetail(date, formatDuration(minutes * 60_000)),
		formatYTick: (minutes: number) => t().duration.minutes(minutes)
	};
}

/** The props the sleep Charts tab passes (see `routes/charts/sleep/+page.svelte`). */
function sleep(days: DailyDurationDay[]) {
	return {
		days,
		ariaLabel: t().charts.sleep.chartAriaLabel,
		formatBarDetail: (date: string, minutes: number) =>
			t().charts.sleep.barDetail(date, formatDuration(minutes * 60_000)),
		formatYTick: formatHourAxisLabel,
		yAxis: 'hours' as const
	};
}

const SEVEN_DAYS: DailyDurationDay[] = [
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

/** The `.hit` element (see `DailyDurationChart.svelte`) carrying a given accessible name — plain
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

describe('DailyDurationChart', () => {
	it('renders one focusable/hoverable bar target per day', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		expect(hitRects()).toHaveLength(7);
	});

	it('gives each bar target a non-actionable `cell` role (not `button`), since it only reveals a detail on hover/focus rather than performing an action', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		for (const hit of hitRects()) {
			expect(hit.getAttribute('role')).toBe('cell');
			expect(hit.getAttribute('tabindex')).toBe('0');
		}
	});

	it('nests the bar targets in a `table`/`row` group, matching one read-only row of daily data', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		await expect.element(page.getByRole('table')).toBeInTheDocument();
		await expect.element(page.getByRole('row')).toBeInTheDocument();
	});

	it('exposes an accessible name on the chart itself', async () => {
		const screen = await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		await expect
			.element(screen.getByRole('img', { name: 'Breastfeeding minutes per day' }))
			.toBeInTheDocument();
	});

	it('gives every bar an accessible name carrying its date and formatted duration, even a zero day', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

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

	it('labels the breastfeeding y-axis gridlines in minutes', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		const yLabels = [...document.querySelectorAll<SVGTextElement>('.y-label')];
		expect(yLabels.map((label) => label.textContent?.trim())).toEqual([
			'0 min',
			'50 min',
			'100 min',
			'150 min'
		]);
	});

	it('shows no visible detail before any bar is hovered or focused', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		expect(detailText()).toBe('');
	});

	it('reveals the hovered bar\u2019s detail, and clears it again on pointer-out', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		const label = `Jul 4: ${formatDuration(90 * 60_000)}`;
		const target = page.elementLocator(hitByLabel(label));
		await target.hover();
		expect(detailText()).toBe(label);

		await target.unhover();
		expect(detailText()).toBe('');
	});

	it('reveals the focused bar\u2019s detail, and clears it again on blur', async () => {
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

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
		await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

		const label = `Jul 1: ${formatDuration(0)}`;
		const target = hitByLabel(label);
		target.focus();
		await tick();

		expect(detailText()).toBe(label);
	});

	it('renders nothing for an empty range, so the caller can show its own empty state', async () => {
		await render(DailyDurationChart, breastfeeding([]));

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
			await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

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
			await render(DailyDurationChart, breastfeeding(SEVEN_DAYS));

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

describe('DailyDurationChart with the sleep tab props', () => {
	const SLEEP_DAYS: DailyDurationDay[] = [
		day('2026-07-01', 14 * 60 + 5),
		day('2026-07-02', 0),
		day('2026-07-03', 12 * 60 + 30),
		day('2026-07-04', 15 * 60),
		day('2026-07-05', 13 * 60 + 45),
		day('2026-07-06', 14 * 60),
		day('2026-07-07', 11 * 60 + 50)
	];

	it('names the chart for sleep', async () => {
		const screen = await render(DailyDurationChart, sleep(SLEEP_DAYS));

		await expect.element(screen.getByRole('img', { name: 'Sleep per day' })).toBeInTheDocument();
	});

	it('labels the y-axis gridlines in whole hours', async () => {
		await render(DailyDurationChart, sleep(SLEEP_DAYS));

		const yLabels = [...document.querySelectorAll<SVGTextElement>('.y-label')];
		expect(yLabels.map((label) => label.textContent?.trim())).toEqual(['0h', '6h', '12h', '18h']);
	});

	it('gives each bar its date and formatted sleep duration', async () => {
		await render(DailyDurationChart, sleep(SLEEP_DAYS));

		const labels = hitRects().map((el) => el.getAttribute('aria-label'));
		expect(labels[0]).toBe('Jul 1: 14h 05m');
		expect(labels[1]).toBe('Jul 2: 0 min');
		expect(labels[3]).toBe('Jul 4: 15h');
	});

	it('keeps the hour labels inside a 320px-wide chart', async () => {
		document.body.style.width = '320px';
		try {
			await render(DailyDurationChart, sleep(SLEEP_DAYS));

			const svg = document.querySelector<SVGSVGElement>('svg');
			if (!svg) throw new Error('no chart svg rendered');
			const svgBounds = svg.getBoundingClientRect();
			for (const label of svg.querySelectorAll<SVGTextElement>('.y-label')) {
				const bounds = label.getBoundingClientRect();
				expect(bounds.left).toBeGreaterThanOrEqual(svgBounds.left);
				expect(bounds.right).toBeLessThanOrEqual(svgBounds.right);
			}
		} finally {
			document.body.style.width = '';
		}
	});
});
