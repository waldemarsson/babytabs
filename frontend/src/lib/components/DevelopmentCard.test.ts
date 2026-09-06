import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import DevelopmentCard from '#lib/components/DevelopmentCard.svelte';
import { DEVELOPMENT_NOTES, type NoteState } from '#lib/development-notes.js';
import { en } from '#lib/i18n/locales/en.js';
import type { LeapState } from '#lib/leap-schedule.js';

/** The week-9 entry, resolved the way `buildNoteStates` hands it over. */
function note(key = 'week9'): NoteState {
	const found = DEVELOPMENT_NOTES.find((candidate) => candidate.key === key);
	if (!found) throw new Error(`no catalogue entry ${key}`);
	return { note: found, status: 'current', startsOn: '2026-03-05' };
}

function leap(overrides: Partial<LeapState> = {}): LeapState {
	return {
		number: 2,
		status: 'ongoing',
		startsOn: '2026-02-26',
		endsOn: '2026-03-06',
		daysUntilStart: -3,
		...overrides
	};
}

function props(overrides: Partial<Parameters<typeof DevelopmentCard>[1]> = {}) {
	return { note: note(), leap: null, onopen: vi.fn(), ...overrides };
}

describe('DevelopmentCard', () => {
	it('names the week and what is changing', async () => {
		const screen = await render(DevelopmentCard, props());

		await expect.element(screen.getByText('Week 9')).toBeInTheDocument();
		await expect.element(screen.getByText('Colour arrives')).toBeInTheDocument();
	});

	it('labels a monthly entry in months, not weeks', async () => {
		const screen = await render(DevelopmentCard, props({ note: note('month18') }));
		await expect.element(screen.getByText('Month 18')).toBeInTheDocument();
	});

	// The whole point of the merge: the block is a headline and a link. A body here is how it grows
	// back into the 140px card it replaced.
	it('never renders the note body', async () => {
		await render(DevelopmentCard, props());

		expect(document.body.textContent).not.toContain(en.development.notes.week9.body);
	});

	it('shows one line when no leap qualifies', async () => {
		await render(DevelopmentCard, props({ leap: null }));

		expect(document.querySelector('.leap')).toBeNull();
	});

	it('adds a second line for an ongoing leap', async () => {
		const screen = await render(DevelopmentCard, props({ leap: leap() }));

		await expect.element(screen.getByText('Leap 2')).toBeInTheDocument();
		await expect.element(screen.getByText('Started 3 days ago')).toBeInTheDocument();
		await expect.element(screen.getByText('Colour arrives')).toBeInTheDocument();
	});

	it('counts down to an upcoming leap', async () => {
		const screen = await render(
			DevelopmentCard,
			props({ leap: leap({ status: 'upcoming', daysUntilStart: 9 }) })
		);
		await expect.element(screen.getByText('Starts in 9 days')).toBeInTheDocument();
	});

	// Leap 10 has no computed end and closes only by a mark, so it can outlive the catalogue's last
	// entry at day 761 — the one case where the annotation appears without its spine.
	it('renders the leap line alone when the catalogue has retired', async () => {
		const screen = await render(
			DevelopmentCard,
			props({ note: null, leap: leap({ number: 10, daysUntilStart: -40 }) })
		);

		await expect.element(screen.getByText('Leap 10')).toBeInTheDocument();
		expect(document.querySelector('.line')).toBeNull();
	});

	it('renders nothing at all when there is neither a note nor a leap', async () => {
		// Not merely empty — absent. An empty block is a container for a hole, and it would leave a
		// gap between the header and the tiles.
		await render(DevelopmentCard, props({ note: null, leap: null }));

		expect(document.querySelector('.development')).toBeNull();
	});

	it('opens the overview when activated, once', async () => {
		const onopen = vi.fn();
		const screen = await render(DevelopmentCard, props({ onopen }));

		await screen.getByRole('button').click();

		expect(onopen).toHaveBeenCalledTimes(1);
	});

	it('is a single focusable control, so the whole block is reachable by keyboard', async () => {
		await render(DevelopmentCard, props({ leap: leap() }));

		const buttons = document.querySelectorAll('button');
		expect(buttons).toHaveLength(1);
		buttons[0]!.focus();
		expect(document.activeElement).toBe(buttons[0]);
	});

	it('carries no mark control — marking lives on the overview', async () => {
		const screen = await render(DevelopmentCard, props({ leap: leap() }));

		await expect.element(screen.getByText('Mark as done')).not.toBeInTheDocument();
		await expect.element(screen.getByText('Mark as started')).not.toBeInTheDocument();
	});
});
