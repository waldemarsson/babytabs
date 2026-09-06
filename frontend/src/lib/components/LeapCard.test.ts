import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import LeapCard from '#lib/components/LeapCard.svelte';
import type { LeapState } from '#lib/leap-schedule.js';

function leap(overrides: Partial<LeapState> = {}): LeapState {
	return {
		number: 5,
		status: 'upcoming',
		startsOn: '2026-07-01',
		endsOn: '2026-07-22',
		daysUntilStart: 9,
		...overrides
	};
}

function props(overrides: Partial<Parameters<typeof LeapCard>[1]> = {}) {
	return {
		leap: leap(),
		onmark: vi.fn(),
		pending: false,
		onopen: vi.fn(),
		...overrides
	};
}

describe('LeapCard', () => {
	it('names the leap and what the baby is working on', async () => {
		const screen = await render(LeapCard, props());

		await expect.element(screen.getByText('Leap 5')).toBeInTheDocument();
		await expect.element(screen.getByText('Relationships')).toBeInTheDocument();
	});

	// The countdown is the reason the card exists two weeks early — it has to read as a warning.
	it('counts down to an upcoming leap', async () => {
		const screen = await render(LeapCard, props({ leap: leap({ daysUntilStart: 9 }) }));
		await expect.element(screen.getByText('Starts in 9 days')).toBeInTheDocument();
	});

	it('says tomorrow rather than "in 1 days"', async () => {
		const screen = await render(LeapCard, props({ leap: leap({ daysUntilStart: 1 }) }));
		await expect.element(screen.getByText('Starts tomorrow')).toBeInTheDocument();
	});

	it('counts up once the leap has started', async () => {
		const screen = await render(
			LeapCard,
			props({ leap: leap({ status: 'ongoing', daysUntilStart: -3 }) })
		);
		await expect.element(screen.getByText('Started 3 days ago')).toBeInTheDocument();
	});

	// An upcoming leap can only be started and an ongoing one only finished — offering both would
	// ask the caregiver a question the card has already answered.
	it('offers "mark as started" while the leap is still ahead', async () => {
		const screen = await render(LeapCard, props());
		await expect
			.element(screen.getByRole('button', { name: 'Mark as started' }))
			.toBeInTheDocument();
	});

	it('offers "mark as done" once the leap is running', async () => {
		const screen = await render(LeapCard, props({ leap: leap({ status: 'ongoing' }) }));
		await expect.element(screen.getByRole('button', { name: 'Mark as done' })).toBeInTheDocument();
	});

	it('reports the mark the caregiver chose', async () => {
		const onmark = vi.fn();
		const screen = await render(LeapCard, props({ onmark, leap: leap({ status: 'ongoing' }) }));

		await screen.getByRole('button', { name: 'Mark as done' }).click();

		expect(onmark).toHaveBeenCalledWith('completed');
	});

	it('surfaces a save failure without losing the card', async () => {
		const screen = await render(
			LeapCard,
			props({ errorMessage: 'Could not save. Please try again.' })
		);

		await expect.element(screen.getByRole('alert')).toHaveTextContent('Could not save.');
		await expect.element(screen.getByText('Relationships')).toBeInTheDocument();
	});

	// Tapping the body opens the overview; the action button sits outside that target so marking
	// never also navigates.
	it('opens the overview when the body is tapped', async () => {
		const onopen = vi.fn();
		const onmark = vi.fn();
		const screen = await render(LeapCard, props({ onopen, onmark }));

		await screen.getByText('Relationships').click();

		expect(onopen).toHaveBeenCalled();
		expect(onmark).not.toHaveBeenCalled();
	});
});
