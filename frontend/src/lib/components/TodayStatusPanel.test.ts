import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import TodayStatusPanel from './TodayStatusPanel.svelte';
import type { VitaminDSummary } from '$lib/events';
import type { TileStatus } from '$lib/today-view-model';
import type { FeedDetail } from '$lib/types';

interface PanelProps {
	sleep: TileStatus;
	feed: TileStatus;
	diaper: TileStatus;
	sleepActive: boolean;
	sleepPending: boolean;
	feedKind: FeedDetail['kind'];
	feedActive: boolean;
	onSleepAction: () => void;
	onFeedAction: () => void;
	onDiaperAction: () => void;
	vitaminD: VitaminDSummary | null;
	vitaminDPending: boolean;
	vitaminDError?: string;
	onLogVitaminD: () => void;
	online: boolean;
}

const PLACEHOLDER: TileStatus = { value: 'Not logged yet' };

function props(overrides: Partial<PanelProps> = {}): PanelProps {
	return {
		sleep: PLACEHOLDER,
		feed: PLACEHOLDER,
		diaper: PLACEHOLDER,
		sleepActive: false,
		sleepPending: false,
		feedKind: 'bottle',
		feedActive: false,
		onSleepAction: vi.fn(),
		onFeedAction: vi.fn(),
		onDiaperAction: vi.fn(),
		vitaminD: null,
		vitaminDPending: false,
		onLogVitaminD: vi.fn(),
		online: true,
		...overrides
	};
}

/** The status tile whose static label matches `text` exactly — `getByText`-style exact match, so
 *  "Sleep" never accidentally picks up "Asleep". Tiles carry no other stable hook: unlike
 *  Timeline's rows, nothing here needs a `data-*` attribute for its own sake. */
function tileButton(text: string): HTMLButtonElement {
	const label = [...document.querySelectorAll<HTMLElement>('.status-tile-label')].find(
		(el) => el.textContent === text
	);
	if (!label) throw new Error(`no tile labeled "${text}"`);
	const button = label.closest('button');
	if (!button) throw new Error(`tile "${text}" is not inside a button`);
	return button;
}

/** Which glyph a tile is showing, told apart by shape rather than by component identity — the
 *  icons render as bare inline `<svg>` with no name or test hook of their own, and `BreastIcon` is
 *  the only one of the two built from circles (`BottleIcon` is a rounded rect plus paths). */
function tileIconShape(text: string): 'breast' | 'bottle' | 'spinner' {
	const icon = tileButton(text).querySelector('.status-tile-icon');
	if (icon?.querySelector('.spinner')) return 'spinner';
	return icon?.querySelector('circle') ? 'breast' : 'bottle';
}

/** The vitamin D strip's root element — a `<button>` while untaken, a plain `<div>` (no click
 *  handler at all) once taken. Distinguishing the tag is the point of several tests below. */
function vitaminDStrip(): HTMLElement {
	const label = document.querySelector<HTMLElement>('.vitamin-d-label');
	if (!label) throw new Error('vitamin D strip was not rendered');
	const strip = label.closest('.vitamin-d-strip');
	if (!strip) throw new Error('vitamin D strip container not found');
	return strip as HTMLElement;
}

function alert(): HTMLElement | null {
	return document.querySelector<HTMLElement>('[role="alert"]');
}

describe('TodayStatusPanel', () => {
	describe('tiles', () => {
		it('always renders all three tiles, even with placeholder values', async () => {
			await render(TodayStatusPanel, props());

			expect(tileButton('Sleep').textContent).toContain('Not logged yet');
			expect(tileButton('Feed').textContent).toContain('Not logged yet');
			expect(tileButton('Diaper').textContent).toContain('Not logged yet');
		});

		it('renders each tile’s populated value and meta', async () => {
			await render(
				TodayStatusPanel,
				props({
					sleep: { value: 'Awake', meta: '1h 24m' },
					feed: { value: 'Bottle 90 ml', meta: '35 min ago' },
					diaper: { value: 'Pee', meta: '10 min ago' }
				})
			);

			expect(tileButton('Sleep').textContent).toContain('Awake');
			expect(tileButton('Sleep').textContent).toContain('1h 24m');
			expect(tileButton('Feed').textContent).toContain('Bottle 90 ml');
			expect(tileButton('Feed').textContent).toContain('35 min ago');
			expect(tileButton('Diaper').textContent).toContain('Pee');
			expect(tileButton('Diaper').textContent).toContain('10 min ago');
		});

		// The panel only ever sees pre-formatted text — an active breastfeed is just another
		// preformatted feed status as far as it's concerned, not a shape it has to recognize.
		it('shows an active breastfeed’s preformatted status in the Feed tile', async () => {
			await render(
				TodayStatusPanel,
				props({ feed: { value: 'Feeding now', meta: 'Left · 5:32' } })
			);

			expect(tileButton('Feed').textContent).toContain('Feeding now');
			expect(tileButton('Feed').textContent).toContain('Left · 5:32');
		});
	});

	describe('sleep tile', () => {
		it('invokes the sleep callback exactly once per tap', async () => {
			const onSleepAction = vi.fn();
			await render(TodayStatusPanel, props({ onSleepAction }));

			tileButton('Sleep').click();

			expect(onSleepAction).toHaveBeenCalledTimes(1);
		});

		it('is disabled offline unless a session is already running', async () => {
			await render(TodayStatusPanel, props({ online: false, sleepActive: false }));

			expect(tileButton('Sleep').disabled).toBe(true);
		});

		// mvp.md §12.3: offline blocks *starting* a timer, never stopping one already running.
		it('stays enabled offline while stopping a running session', async () => {
			await render(TodayStatusPanel, props({ online: false, sleepActive: true }));

			expect(tileButton('Sleep').disabled).toBe(false);
		});

		it('disables the tile while pending, so a double-tap cannot fire it twice', async () => {
			await render(TodayStatusPanel, props({ sleepPending: true }));

			const button = tileButton('Sleep');
			expect(button.disabled).toBe(true);
			expect(button.getAttribute('aria-busy')).toBe('true');
		});
	});

	describe('feed tile', () => {
		// The value text no longer names the method ("Bottle 90 ml" / "Breast · L10/R8" both
		// overflowed a third of the row), so the icon has to carry it.
		it('picks its glyph from the feed method it is reporting', async () => {
			const screen = await render(TodayStatusPanel, props({ feedKind: 'breastfeed' }));
			expect(tileIconShape('Feed')).toBe('breast');

			await screen.rerender(props({ feedKind: 'bottle' }));
			expect(tileIconShape('Feed')).toBe('bottle');
		});

		// Same live treatment as a running sleep — a filled sage tile against its neutral siblings.
		it('fills sage while a breastfeed session is running', async () => {
			await render(TodayStatusPanel, props({ feedKind: 'breastfeed', feedActive: true }));

			expect(tileButton('Feed').classList.contains('primary')).toBe(true);
		});

		it('stays neutral when no session is running', async () => {
			await render(TodayStatusPanel, props({ feedKind: 'breastfeed', feedActive: false }));

			expect(tileButton('Feed').classList.contains('primary')).toBe(false);
		});
	});

	describe('feed and diaper tiles', () => {
		it('stay tappable while offline — their own screens own the offline messaging', async () => {
			const onFeedAction = vi.fn();
			const onDiaperAction = vi.fn();
			await render(TodayStatusPanel, props({ online: false, onFeedAction, onDiaperAction }));

			expect(tileButton('Feed').disabled).toBe(false);
			expect(tileButton('Diaper').disabled).toBe(false);

			tileButton('Feed').click();
			tileButton('Diaper').click();

			expect(onFeedAction).toHaveBeenCalledTimes(1);
			expect(onDiaperAction).toHaveBeenCalledTimes(1);
		});
	});

	describe('vitamin D strip', () => {
		it('is actionable and logs the dose on tap while untaken and online', async () => {
			const onLogVitaminD = vi.fn();
			await render(TodayStatusPanel, props({ onLogVitaminD }));

			const strip = vitaminDStrip();
			expect(strip.tagName).toBe('BUTTON');
			expect(strip.textContent).toContain('Not given yet');
			expect((strip as HTMLButtonElement).disabled).toBe(false);

			strip.dispatchEvent(new MouseEvent('click', { bubbles: true }));

			expect(onLogVitaminD).toHaveBeenCalledTimes(1);
		});

		it('is disabled while offline', async () => {
			await render(TodayStatusPanel, props({ online: false }));

			expect((vitaminDStrip() as HTMLButtonElement).disabled).toBe(true);
		});

		it('shows the pending copy and is disabled while a post is in flight', async () => {
			await render(TodayStatusPanel, props({ vitaminDPending: true }));

			const strip = vitaminDStrip();
			expect(strip.textContent).toContain('Logging…');
			expect((strip as HTMLButtonElement).disabled).toBe(true);
			expect(strip.getAttribute('aria-busy')).toBe('true');
		});

		// The same in-place icon swap the status tiles do, so a tap reads as "working" rather than
		// as the strip merely going grey.
		it('swaps its icon for a spinner while a post is in flight', async () => {
			const screen = await render(TodayStatusPanel, props({ vitaminDPending: true }));
			expect(vitaminDStrip().querySelector('.spinner')).not.toBeNull();

			await screen.rerender(props({ vitaminDPending: false }));
			expect(vitaminDStrip().querySelector('.spinner')).toBeNull();
		});

		it('shows the clock time and logger, and is inert, once taken', async () => {
			const dose: VitaminDSummary = {
				eventId: 'v1',
				at: '2026-07-31T06:00:00Z',
				loggedByName: 'Ada'
			};
			const onLogVitaminD = vi.fn();
			await render(TodayStatusPanel, props({ vitaminD: dose, onLogVitaminD }));

			const strip = vitaminDStrip();
			// 06:00Z is 08:00 Stockholm (the app zone) — see format.test.ts's device-zone note.
			expect(strip.tagName).toBe('DIV');
			expect(strip.textContent).toContain('08:00');
			expect(strip.textContent).toContain('Ada');

			strip.dispatchEvent(new MouseEvent('click', { bubbles: true }));
			expect(onLogVitaminD).not.toHaveBeenCalled();
		});

		it('falls back to the bare time when no logger name is available', async () => {
			const dose: VitaminDSummary = {
				eventId: 'v1',
				at: '2026-07-31T06:00:00Z',
				loggedByName: null
			};
			await render(TodayStatusPanel, props({ vitaminD: dose }));

			expect(vitaminDStrip().textContent).toContain('08:00');
		});
	});

	describe('errors', () => {
		it('renders the error message as an accessible alert', async () => {
			await render(TodayStatusPanel, props({ vitaminDError: 'Something went wrong.' }));

			expect(alert()?.textContent).toBe('Something went wrong.');
		});

		it('renders no alert when there is no error', async () => {
			await render(TodayStatusPanel, props());

			expect(alert()).toBeNull();
		});
	});
});
