import { describe, expect, it } from 'vitest';
import { render } from 'vitest-browser-svelte';
import TodaySummaryCard from './TodaySummaryCard.svelte';
import type { SummaryRow } from '#lib/today-view-model.js';

const SLEEP: SummaryRow = { kind: 'sleep', total: '6h 42m', breakdown: '4 naps' };
const FEED: SummaryRow = { kind: 'feed', total: '1h 05m · 180 ml', breakdown: '6 feeds' };
const DIAPERS: SummaryRow = { kind: 'diapers', total: '7', breakdown: '5 pee · 3 poop' };

function labels(): (string | null)[] {
	return [...document.querySelectorAll('.summary-label')].map((el) => el.textContent);
}

describe('TodaySummaryCard', () => {
	it('renders one row per type, in the status tile row’s order', async () => {
		await render(TodaySummaryCard, { rows: [SLEEP, FEED, DIAPERS] });

		expect(labels()).toEqual(['Sleep', 'Feed', 'Diapers']);
	});

	it('renders each row’s total and breakdown', async () => {
		await render(TodaySummaryCard, { rows: [SLEEP, FEED, DIAPERS] });

		const rows = [...document.querySelectorAll('.summary-row')].map((row) => row.textContent);
		expect(rows[0]).toContain('6h 42m');
		expect(rows[0]).toContain('4 naps');
		expect(rows[1]).toContain('1h 05m · 180 ml');
		expect(rows[1]).toContain('6 feeds');
		expect(rows[2]).toContain('7');
		expect(rows[2]).toContain('5 pee · 3 poop');
	});

	// The point of the shape: a type with nothing logged today contributes no row at all, rather
	// than a row of dashes holding space open.
	it('renders nothing for a type the route left out', async () => {
		await render(TodaySummaryCard, { rows: [SLEEP] });

		expect(labels()).toEqual(['Sleep']);
		expect(document.querySelectorAll('.summary-row')).toHaveLength(1);
	});

	// Dropping the *middle* type is what proves the order survives the filtering — with only the
	// ends missing, a card that sorted wrongly would still look right.
	it('keeps the order when the middle type is missing', async () => {
		await render(TodaySummaryCard, { rows: [SLEEP, DIAPERS] });

		expect(labels()).toEqual(['Sleep', 'Diapers']);
	});

	it('renders an empty card for no rows at all', async () => {
		await render(TodaySummaryCard, { rows: [] });

		expect(document.querySelectorAll('.summary-row')).toHaveLength(0);
	});

	// The alignment the old two-line value block existed to protect, restated for the row axis:
	// the totals share a right edge. Measured at 320px of *content* — `.today` carries 20px of side
	// padding, so 360px never reaches the card — with every field at its longest realistic value.
	it('keeps the totals on a shared right edge at 320px', async () => {
		document.body.style.width = '320px';
		try {
			await render(TodaySummaryCard, {
				rows: [
					{ kind: 'sleep', total: '14h 25m', breakdown: '12 naps' },
					{ kind: 'feed', total: '3h 45m · 1250 ml', breakdown: '14 feeds' },
					{ kind: 'diapers', total: '18', breakdown: '9 pee · 7 poop · 2 empty' }
				]
			});

			const card = document.querySelector('.summary-card');
			if (!card) throw new Error('no summary card');
			const cardRight = Math.round(card.getBoundingClientRect().right);

			const rights = [...document.querySelectorAll<HTMLElement>('.summary-total')].map((total) =>
				Math.round(total.getBoundingClientRect().right)
			);
			expect(rights).toHaveLength(3);
			expect(new Set(rights).size).toBe(1);

			// And that shared edge is the card's own, inside its 14px padding — a total pushed past it
			// by a long breakdown would still agree with its siblings while spilling off the card.
			expect(cardRight - (rights[0] ?? 0)).toBe(14);

			// Every row stays one line tall; a wrap would be the row layout losing the thing it was
			// chosen for.
			const heights = [...document.querySelectorAll<HTMLElement>('.summary-row')].map((row) =>
				Math.round(row.getBoundingClientRect().height)
			);
			expect(new Set(heights).size).toBe(1);
		} finally {
			document.body.style.width = '';
		}
	});
});
