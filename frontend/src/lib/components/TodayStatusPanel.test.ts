import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import TodayStatusPanel from './TodayStatusPanel.svelte';
import type { VitaminDSummary } from '#lib/events.js';
import type { TileStatus, TrackedKind } from '#lib/today-view-model.js';
import type { FeedDetail } from '#lib/types.js';

/** Every kind enabled — what a household that tracks all four sends, and the baseline the
 *  pre-preferences cases below were written against. */
const ALL_KINDS: TrackedKind[] = ['sleep', 'feed', 'diaper', 'vitaminD'];

interface PanelProps {
	kinds: TrackedKind[];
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
	vitaminDLate: boolean;
	vitaminDMissedYesterday: boolean;
	online: boolean;
}

const PLACEHOLDER: TileStatus = { value: 'Not yet' };

function props(overrides: Partial<PanelProps> = {}): PanelProps {
	return {
		kinds: ALL_KINDS,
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
		vitaminDLate: false,
		vitaminDMissedYesterday: false,
		online: true,
		...overrides
	};
}

/** The tile whose static label matches `text` exactly — `getByText`-style exact match, so "Sleep"
 *  never accidentally picks up "Asleep". Tiles carry no other stable hook: unlike Timeline's rows,
 *  nothing here needs a `data-*` attribute for its own sake. Returns the tile's root whether it is
 *  a button or the inert div a tile with no action renders as. */
function tile(text: string): HTMLElement {
	const label = [...document.querySelectorAll<HTMLElement>('.status-tile-label')].find(
		(el) => el.textContent === text
	);
	if (!label) throw new Error(`no tile labeled "${text}"`);
	const root = label.closest('.status-tile');
	if (!root) throw new Error(`tile "${text}" has no root`);
	return root as HTMLElement;
}

/** Every rendered tile's label, in DOM order — the grid's contents and ordering in one read. */
function tileLabels(): string[] {
	return [...document.querySelectorAll('.status-grid .status-tile-label')].map(
		(el) => el.textContent ?? ''
	);
}

/** The same tile, asserted to be tappable. Every caller below that reads `.disabled` or clicks
 *  goes through this, so a tile silently losing its button-ness fails loudly here. */
function tileButton(text: string): HTMLButtonElement {
	const root = tile(text);
	if (root.tagName !== 'BUTTON') throw new Error(`tile "${text}" is not a button`);
	return root as HTMLButtonElement;
}

/** Which glyph a tile is showing, told apart by shape rather than by component identity — the
 *  icons render as bare inline `<svg>` with no name or test hook of their own, and `BreastIcon` is
 *  the only one of the two built from circles (`BottleIcon` is a rounded rect plus paths). */
function tileIconShape(text: string): 'breast' | 'bottle' | 'spinner' {
	const icon = tileButton(text).querySelector('.status-tile-icon');
	if (icon?.querySelector('.spinner')) return 'spinner';
	return icon?.querySelector('circle') ? 'breast' : 'bottle';
}

/** The vitamin D cell — a `<button>` while untaken, a plain `<div>` (no click handler at all)
 *  once taken. Distinguishing the tag is the point of several tests below. */
function vitaminDTile(): HTMLElement {
	return tile('Vitamin D');
}

function alert(): HTMLElement | null {
	return document.querySelector<HTMLElement>('[role="alert"]');
}

describe('TodayStatusPanel', () => {
	describe('tiles', () => {
		it('always renders all four tiles, even with placeholder values', async () => {
			await render(TodayStatusPanel, props());

			expect(tileButton('Sleep').textContent).toContain('Not yet');
			expect(tileButton('Feed').textContent).toContain('Not yet');
			expect(tileButton('Diaper').textContent).toContain('Not yet');
			expect(vitaminDTile().textContent).toContain('Not given');
		});

		// Vitamin D is a peer in the grid now, not the full-width strip below it.
		it('lays the four tiles out as a single grid', async () => {
			await render(TodayStatusPanel, props());

			const labels = [...document.querySelectorAll('.status-grid .status-tile-label')].map(
				(el) => el.textContent
			);
			expect(labels).toEqual(['Sleep', 'Feed', 'Diaper', 'Vitamin D']);
		});

		it('renders exactly the kinds it is given, in the order given', async () => {
			await render(TodayStatusPanel, props({ kinds: ['sleep', 'diaper'] }));

			expect(tileLabels()).toEqual(['Sleep', 'Diaper']);
		});

		it('drops the vitamin D tile when the household does not track it', async () => {
			await render(TodayStatusPanel, props({ kinds: ['sleep', 'feed', 'diaper'] }));

			expect(tileLabels()).not.toContain('Vitamin D');
			expect(document.querySelector('.status-tile-warning-icon')).toBeNull();
		});

		it('renders no grid at all when nothing is tracked', async () => {
			await render(TodayStatusPanel, props({ kinds: [] }));

			// Not merely empty — absent. An empty grid box is a container for a hole.
			expect(document.querySelector('.status-grid')).toBeNull();
			expect(tileLabels()).toEqual([]);
		});

		// A 3-tile household would otherwise leave a ragged gap in the bottom-right cell.
		it('spans the last tile across both columns when the count is odd', async () => {
			await render(TodayStatusPanel, props({ kinds: ['sleep', 'feed', 'diaper'] }));

			const [first, , last] = [...document.querySelectorAll<HTMLElement>('.status-tile')];
			expect(last!.getBoundingClientRect().width).toBeGreaterThan(
				first!.getBoundingClientRect().width * 1.5
			);
		});

		it('leaves a full 2×2 in two equal columns', async () => {
			await render(TodayStatusPanel, props());

			const [first, , , fourth] = [...document.querySelectorAll<HTMLElement>('.status-tile')];
			expect(fourth!.getBoundingClientRect().width).toBeCloseTo(
				first!.getBoundingClientRect().width,
				0
			);
		});

		it('renders a single tracked kind as one full-width tile', async () => {
			await render(TodayStatusPanel, props({ kinds: ['diaper'] }));

			const grid = document.querySelector('.status-grid')!;
			const only = document.querySelector<HTMLElement>('.status-tile')!;
			expect(tileLabels()).toEqual(['Diaper']);
			expect(only.getBoundingClientRect().width).toBeCloseTo(grid.getBoundingClientRect().width, 0);
		});

		it('still surfaces a vitamin D error after the tile is toggled away mid-request', async () => {
			await render(
				TodayStatusPanel,
				props({ kinds: ['sleep'], vitaminDError: 'Could not save the dose' })
			);

			expect(document.querySelector('[role="alert"]')?.textContent).toBe('Could not save the dose');
		});

		// Meta belongs on the label row, not appended to the value — joined onto one line it
		// ellipses away at 360px (see StatusTile's comment). Asserted per slot so a regression to
		// the joined form fails here rather than merely looking cramped.
		it('puts the value and its meta in separate slots', async () => {
			await render(TodayStatusPanel, props({ sleep: { value: 'Awake', meta: '1h 24m' } }));

			const sleepTile = tile('Sleep');
			expect(sleepTile.querySelector('.status-tile-value')?.textContent).toBe('Awake');
			expect(sleepTile.querySelector('.status-tile-meta')?.textContent).toBe('1h 24m');
		});

		it('renders no meta slot at all when a tile has none', async () => {
			await render(TodayStatusPanel, props({ sleep: { value: 'Not yet' } }));

			const sleepTile = tile('Sleep');
			expect(sleepTile.querySelector('.status-tile-value')?.textContent).toBe('Not yet');
			expect(sleepTile.querySelector('.status-tile-meta')).toBeNull();
		});

		// Codifies the measurement that drove the meta off the value line. Unlike the summary card's
		// values, `.status-tile-value` is `nowrap` + ellipsis, so a string too wide for its cell is
		// silently truncated rather than wrapped — `scrollWidth` is the only signal it happened.
		//
		// 320px, not 360: `.today` carries 20px of side padding, so that is the width the grid
		// actually gets on the narrowest phone the design targets. Measuring at 360 flatters every
		// tile by 20px and hid three real clips when this test was first written.
		it('clips nothing at the narrowest screen with the longest realistic content', async () => {
			document.body.style.width = '320px';
			try {
				await render(
					TodayStatusPanel,
					props({
						sleep: { value: 'Not yet', meta: '1h 24m' },
						feed: { value: 'Bottle', meta: '35 min ago' },
						diaper: { value: 'Nothing', meta: '1h 05m ago' },
						// Untaken, deliberately: "Not given" is the longest string this tile ever
						// shows, and a taken dose ("08:00" / a name) would not exercise the limit.
						vitaminD: null
					})
				);

				const clipped = [
					...document.querySelectorAll<HTMLElement>(
						'.status-tile-value, .status-tile-label, .status-tile-meta'
					)
				]
					.filter((el) => el.scrollWidth > el.clientWidth)
					.map((el) => el.textContent);

				expect(clipped).toEqual([]);
			} finally {
				document.body.style.width = '';
			}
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

	describe('vitamin D tile', () => {
		it('is actionable and logs the dose on tap while untaken and online', async () => {
			const onLogVitaminD = vi.fn();
			await render(TodayStatusPanel, props({ onLogVitaminD }));

			const cell = vitaminDTile();
			expect(cell.tagName).toBe('BUTTON');
			expect(cell.textContent).toContain('Not given');
			expect((cell as HTMLButtonElement).disabled).toBe(false);

			cell.dispatchEvent(new MouseEvent('click', { bubbles: true }));

			expect(onLogVitaminD).toHaveBeenCalledTimes(1);
		});

		it('is disabled while offline', async () => {
			await render(TodayStatusPanel, props({ online: false }));

			expect((vitaminDTile() as HTMLButtonElement).disabled).toBe(true);
		});

		it('shows the pending copy and is disabled while a post is in flight', async () => {
			await render(TodayStatusPanel, props({ vitaminDPending: true }));

			const cell = vitaminDTile();
			expect(cell.textContent).toContain('Logging…');
			expect((cell as HTMLButtonElement).disabled).toBe(true);
			expect(cell.getAttribute('aria-busy')).toBe('true');
		});

		// The same in-place icon swap the status tiles do, so a tap reads as "working" rather than
		// as the strip merely going grey.
		it('swaps its icon for a spinner while a post is in flight', async () => {
			const screen = await render(TodayStatusPanel, props({ vitaminDPending: true }));
			expect(vitaminDTile().querySelector('.spinner')).not.toBeNull();

			await screen.rerender(props({ vitaminDPending: false }));
			expect(vitaminDTile().querySelector('.spinner')).toBeNull();
		});

		it('shows the clock time and logger, and is inert, once taken', async () => {
			const dose: VitaminDSummary = {
				eventId: 'v1',
				at: '2026-07-31T06:00:00Z',
				loggedByName: 'Ada'
			};
			const onLogVitaminD = vi.fn();
			await render(TodayStatusPanel, props({ vitaminD: dose, onLogVitaminD }));

			const cell = vitaminDTile();
			// 06:00Z is 08:00 Stockholm (the app zone) — see format.test.ts's device-zone note.
			expect(cell.tagName).toBe('DIV');
			expect(cell.textContent).toContain('08:00');
			expect(cell.textContent).toContain('Ada');

			cell.dispatchEvent(new MouseEvent('click', { bubbles: true }));
			expect(onLogVitaminD).not.toHaveBeenCalled();
		});

		it('falls back to the bare time when no logger name is available', async () => {
			const dose: VitaminDSummary = {
				eventId: 'v1',
				at: '2026-07-31T06:00:00Z',
				loggedByName: null
			};
			await render(TodayStatusPanel, props({ vitaminD: dose }));

			expect(vitaminDTile().textContent).toContain('08:00');
		});

		describe('late warning', () => {
			it('shows the warning skin and its cue while untaken and late', async () => {
				await render(TodayStatusPanel, props({ vitaminD: null, vitaminDLate: true }));

				const cell = vitaminDTile();
				expect(cell.classList.contains('warning')).toBe(true);
				expect(cell.querySelector('.sr-only')).not.toBeNull();
			});

			it('shows neither while untaken and not late', async () => {
				await render(TodayStatusPanel, props({ vitaminD: null, vitaminDLate: false }));

				const cell = vitaminDTile();
				expect(cell.classList.contains('warning')).toBe(false);
				expect(cell.querySelector('.sr-only')).toBeNull();
			});

			it('never warns once taken, whatever the flags say, and stays a non-button', async () => {
				const dose: VitaminDSummary = {
					eventId: 'v1',
					at: '2026-07-31T06:00:00Z',
					loggedByName: 'Ada'
				};
				await render(
					TodayStatusPanel,
					props({
						vitaminD: dose,
						vitaminDLate: true,
						vitaminDMissedYesterday: true
					})
				);

				const cell = vitaminDTile();
				expect(cell.tagName).toBe('DIV');
				expect(cell.classList.contains('warning')).toBe(false);
				expect(cell.querySelector('.sr-only')).toBeNull();
			});
		});

		describe('missed-yesterday note', () => {
			it('occupies the meta row when set', async () => {
				await render(TodayStatusPanel, props({ vitaminD: null, vitaminDMissedYesterday: true }));

				const meta = vitaminDTile().querySelector('.status-tile-meta');
				expect(meta?.textContent).toBe('Missed yesterday');
			});

			it('is absent when unset', async () => {
				await render(TodayStatusPanel, props({ vitaminD: null, vitaminDMissedYesterday: false }));

				expect(vitaminDTile().querySelector('.status-tile-meta')).toBeNull();
			});

			it('survives the vitaminDPending frame', async () => {
				await render(
					TodayStatusPanel,
					props({ vitaminD: null, vitaminDPending: true, vitaminDMissedYesterday: true })
				);

				const cell = vitaminDTile();
				expect(cell.textContent).toContain('Logging…');
				const meta = cell.querySelector('.status-tile-meta');
				expect(meta?.textContent).toBe('Missed yesterday');
			});

			it('never competes with the taken dose’s clock time for the meta row', async () => {
				const dose: VitaminDSummary = {
					eventId: 'v1',
					at: '2026-07-31T06:00:00Z',
					loggedByName: 'Ada'
				};
				await render(TodayStatusPanel, props({ vitaminD: dose, vitaminDMissedYesterday: true }));

				const meta = vitaminDTile().querySelector('.status-tile-meta');
				// 06:00Z is 08:00 Stockholm.
				expect(meta?.textContent).toBe('08:00');
			});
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
