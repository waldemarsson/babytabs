import { describe, expect, it } from 'vitest';
import { render } from 'vitest-browser-svelte';
import TodaySummaryCard from './TodaySummaryCard.svelte';
import type { SummaryColumn } from '$lib/today-view-model';

interface CardProps {
	sleep: SummaryColumn;
	feed: SummaryColumn;
	diapers: SummaryColumn;
}

const NONE: SummaryColumn = { values: ['—'] };

function props(overrides: Partial<CardProps> = {}): CardProps {
	return { sleep: NONE, feed: NONE, diapers: NONE, ...overrides };
}

/** The column under the given label. Columns carry no test hook of their own — the label is the
 *  stable handle, and the three are distinct words. */
function column(label: string): HTMLElement {
	const found = [...document.querySelectorAll<HTMLElement>('.summary-label')].find(
		(el) => el.textContent === label
	);
	if (!found) throw new Error(`no summary column labeled "${label}"`);
	const container = found.closest('.summary-column');
	if (!container) throw new Error(`column "${label}" has no container`);
	return container as HTMLElement;
}

describe('TodaySummaryCard', () => {
	it('renders all three columns in the status tile row’s order', async () => {
		await render(TodaySummaryCard, props());

		const labels = [...document.querySelectorAll('.summary-label')].map((el) => el.textContent);
		expect(labels).toEqual(['Sleep', 'Feed', 'Diapers']);
	});

	it('renders each column’s value and sub-line', async () => {
		await render(
			TodaySummaryCard,
			props({
				sleep: { values: ['6h 42m'], meta: '4 naps' },
				feed: { values: ['1h 05m', '180 ml'], meta: '6 feeds' },
				diapers: { values: ['7'], meta: '5 pee · 3 poop' }
			})
		);

		expect(column('Sleep').textContent).toContain('6h 42m');
		expect(column('Sleep').textContent).toContain('4 naps');
		expect(column('Feed').textContent).toContain('1h 05m');
		expect(column('Feed').textContent).toContain('180 ml');
		expect(column('Feed').textContent).toContain('6 feeds');
		expect(column('Diapers').textContent).toContain('7');
		expect(column('Diapers').textContent).toContain('5 pee · 3 poop');
	});

	// A column with nothing logged keeps its place in the grid rather than collapsing, so the three
	// stay aligned with the tiles above — but it has no count to show.
	it('omits the sub-line for a column with nothing logged', async () => {
		await render(TodaySummaryCard, props({ sleep: { values: ['—'] } }));

		expect(column('Sleep').textContent).toContain('—');
		expect(column('Sleep').querySelector('.summary-meta')).toBeNull();
	});

	// The fix for what the rendered lockup exposed: the feed column is two lines and the others are
	// one, so without a fixed-height value block its "6 feeds" sat a line below its neighbours.
	it('keeps every column’s sub-line on one baseline despite the two-line feed value', async () => {
		document.body.style.width = '360px';
		try {
			await render(
				TodaySummaryCard,
				props({
					sleep: { values: ['6h 42m'], meta: '4 naps' },
					feed: { values: ['1h 05m', '180 ml'], meta: '6 feeds' },
					diapers: { values: ['7'], meta: '5 pee · 3 poop' }
				})
			);

			const tops = [...document.querySelectorAll<HTMLElement>('.summary-meta')].map((meta) =>
				Math.round(meta.getBoundingClientRect().top)
			);
			expect(tops).toHaveLength(3);
			expect(new Set(tops).size).toBe(1);
		} finally {
			document.body.style.width = '';
		}
	});

	// The tightest the card ever gets: a mixed feed day on the narrowest phone the design targets,
	// with every column at its longest. The guard is the *two-line budget*, not horizontal
	// overflow — values wrap freely, so nothing can ever spill sideways, but a value wrapping to a
	// third line grows its column past `min-height: 2.4em` and drags that column's meta out of
	// line with the other two. That is the failure this has to catch.
	it('keeps the longest realistic values inside the two-line block at 360px', async () => {
		document.body.style.width = '360px';
		try {
			await render(
				TodaySummaryCard,
				props({
					sleep: { values: ['14h 25m'], meta: '12 naps' },
					feed: { values: ['3h 45m', '1250 ml'], meta: '14 feeds' },
					diapers: { values: ['18'], meta: '9 pee · 7 poop · 2 nothing' }
				})
			);

			// 2.4em at the block's own 15px is two 1.2 line-heights; a third line takes it past 54px.
			const TWO_LINE_BUDGET_PX = 36;
			const overgrown = [...document.querySelectorAll<HTMLElement>('.summary-values')]
				.filter((block) => block.getBoundingClientRect().height > TWO_LINE_BUDGET_PX + 1)
				.map((block) => block.textContent);

			expect(overgrown).toEqual([]);

			// And the alignment that budget exists to protect still holds at these lengths.
			const tops = [...document.querySelectorAll<HTMLElement>('.summary-meta')].map((meta) =>
				Math.round(meta.getBoundingClientRect().top)
			);
			expect(new Set(tops).size).toBe(1);
		} finally {
			document.body.style.width = '';
		}
	});

	it('renders the card heading', async () => {
		await render(TodaySummaryCard, props());

		expect(document.querySelector('.summary-heading')?.textContent).toBe('Today so far');
	});
});
