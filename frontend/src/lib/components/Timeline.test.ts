import { afterEach, describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import Timeline from './Timeline.svelte';
import { setLocale } from '#lib/i18n/state.svelte.js';
import type { TimelineSection } from '#lib/today-view-model.js';
import type { TimelineEvent } from '#lib/types.js';

function event(overrides: Partial<TimelineEvent> = {}): TimelineEvent {
	return {
		id: 'e1',
		at: '2026-07-31T10:05:00Z',
		endedAt: '2026-07-31T10:05:00Z',
		detail: { kind: 'bottle', amountMl: 90 },
		loggedByInitial: 'A',
		dayMinutes: null,
		...overrides
	};
}

const SECTION_DATES: Record<TimelineSection['id'], string> = {
	today: '2026-07-31',
	yesterday: '2026-07-30'
};

function sections(...defs: [TimelineSection['id'], TimelineEvent[]][]): TimelineSection[] {
	return defs.map(([id, events]) => ({ id, date: SECTION_DATES[id], events }));
}

const TODAY_E1 = { sectionId: 'today', eventId: 'e1' } as const;

/** The rendered row for an event id. Rows carry `data-event-id` for exactly this reason — they have
 *  no accessible name of their own, being a grid of time/icon/description/avatar. A session crossing
 *  midnight is rendered once per section, so `sectionId` picks the copy; without it, the first. */
function row(eventId: string, sectionId?: TimelineSection['id']): HTMLElement {
	const section = sectionId ? `[data-section-id="${sectionId}"]` : '';
	const element = document.querySelector<HTMLElement>(`[data-event-id="${eventId}"]${section}`);
	if (!element) throw new Error(`no rendered row for event ${eventId}`);
	return element;
}

function pointer(type: string, x = 0, y = 0): PointerEvent {
	return new PointerEvent(type, { clientX: x, clientY: y, bubbles: true });
}

/** Presses and holds past the long-press threshold, then releases. Real timers rather than fake
 *  ones: the component's timer is started from a real pointer event and the browser dispatches
 *  those asynchronously, so faking the clock here would race the gesture rather than control it. */
async function longPress(eventId: string): Promise<void> {
	row(eventId).dispatchEvent(pointer('pointerdown'));
	await new Promise((resolve) => setTimeout(resolve, 600));
	row(eventId).dispatchEvent(pointer('pointerup'));
}

function tap(eventId: string): void {
	row(eventId).dispatchEvent(pointer('pointerdown'));
	row(eventId).dispatchEvent(pointer('pointerup'));
}

describe('Timeline', () => {
	describe('sections', () => {
		it('renders both headings, today above yesterday', async () => {
			const screen = await render(Timeline, {
				sections: sections(['today', [event({ id: 't1' })]], ['yesterday', [event({ id: 'y1' })]])
			});

			await expect.element(screen.getByText('Today')).toBeInTheDocument();
			await expect.element(screen.getByText('Yesterday')).toBeInTheDocument();
			// Order is the section order, not the DOM query order — assert it positionally.
			expect(
				row('t1').compareDocumentPosition(row('y1')) & Node.DOCUMENT_POSITION_FOLLOWING
			).toBeTruthy();
		});

		// The small-hours state: nothing logged today yet, yesterday still full. A bare "Today"
		// heading over nothing would duplicate the empty card the route renders above.
		it('renders only the heading it is given', async () => {
			const screen = await render(Timeline, {
				sections: sections(['yesterday', [event({ id: 'y1' })]])
			});

			await expect.element(screen.getByText('Yesterday')).toBeInTheDocument();
			expect(screen.getByText('Today').elements()).toHaveLength(0);
		});

		it('renders nothing at all for a baby with no events', async () => {
			const screen = await render(Timeline, { sections: [] });

			expect(screen.getByText('Today').elements()).toHaveLength(0);
			expect(screen.getByText('Yesterday').elements()).toHaveLength(0);
			expect(document.querySelectorAll('[data-event-id]')).toHaveLength(0);
		});

		it('keeps rows in the order the section supplies', async () => {
			await render(Timeline, {
				sections: sections([
					'today',
					[event({ id: 'newest' }), event({ id: 'middle' }), event({ id: 'oldest' })]
				])
			});

			const ids = [...document.querySelectorAll('[data-event-id]')].map((el) =>
				el.getAttribute('data-event-id')
			);
			expect(ids).toEqual(['newest', 'middle', 'oldest']);
		});
	});

	describe('time column', () => {
		it('shows a range for a finished durational event', async () => {
			const screen = await render(Timeline, {
				sections: sections([
					'today',
					[
						event({
							at: '2026-07-31T10:00:00Z',
							endedAt: '2026-07-31T10:30:00Z',
							detail: { kind: 'sleep', durationMinutes: 30 }
						})
					]
				])
			});

			// The app zone is Europe/Stockholm, so 10:00Z renders as 12:00 — while the *browser*
			// context this runs in is Pacific/Auckland (see vite.config.ts), where the same instant
			// is 22:00 the same day. That gap is the assertion: an unpinned `formatClockTime` fails
			// here rather than quietly rendering the viewer's device time.
			await expect.element(screen.getByText('12:00–12:30')).toBeInTheDocument();
		});

		it('shows an open-ended dash while an event is still running', async () => {
			const screen = await render(Timeline, {
				sections: sections([
					'today',
					[
						event({
							at: '2026-07-31T10:00:00Z',
							endedAt: null,
							detail: { kind: 'sleep', durationMinutes: 30 }
						})
					]
				])
			});

			await expect.element(screen.getByText('12:00 –')).toBeInTheDocument();
		});

		// The backend stores EndTime == StartTime on the instant kinds, so keying the shape off the
		// timestamps rather than the kind would render these as a zero-length range.
		it('shows a bare time for the instant kinds', async () => {
			const screen = await render(Timeline, {
				sections: sections([
					'today',
					[event({ at: '2026-07-31T10:05:00Z', endedAt: '2026-07-31T10:05:00Z' })]
				])
			});

			await expect.element(screen.getByText('12:05')).toBeInTheDocument();
		});
	});

	describe('vitamin D', () => {
		it('shows the icon, a bare instant time, and the localized description', async () => {
			const screen = await render(Timeline, {
				sections: sections([
					'today',
					[
						event({
							at: '2026-07-31T06:00:00Z',
							endedAt: '2026-07-31T06:00:00Z',
							detail: { kind: 'vitaminD', drops: 5 }
						})
					]
				])
			});

			// 06:00Z is 08:00 Stockholm — see the app-zone note at the top of this suite's sibling,
			// format.test.ts.
			await expect.element(screen.getByText('08:00')).toBeInTheDocument();
			await expect.element(screen.getByText('5 drops')).toBeInTheDocument();
		});

		// The route decides what a tap means; Timeline only reports it. What makes the tap "inert"
		// for vitamin D is the route's `handleEventTap` having no case for it — not tested here,
		// since routes have no browser harness (see the plan's risk note). This asserts Timeline's
		// half of the contract: the gesture is still reported like any other row's, kind included.
		it('still reports a tap on a vitamin D row, for the route to ignore', async () => {
			const onEventTap = vi.fn();
			await render(Timeline, {
				sections: sections(['today', [event({ detail: { kind: 'vitaminD', drops: 5 } })]]),
				onEventTap
			});

			tap('e1');

			expect(onEventTap).toHaveBeenCalledExactlyOnceWith('e1', 'vitaminD');
		});

		// The route now routes a breastfeed tap to the segment editor (completed) or the live screen
		// (active). Timeline's side of that is only to report the gesture with the kind attached —
		// it knows nothing about either destination.
		it('reports a tap on a breastfeed row, for the route to send to the editor', async () => {
			const onEventTap = vi.fn();
			await render(Timeline, {
				sections: sections([
					'today',
					[
						event({
							detail: { kind: 'breastfeed', durationMinutes: 25, leftMinutes: 15, rightMinutes: 10 }
						})
					]
				]),
				onEventTap
			});

			tap('e1');

			expect(onEventTap).toHaveBeenCalledExactlyOnceWith('e1', 'breastfeed');
		});

		it('retains long-press-to-delete on a breastfeed row', async () => {
			const onEventLongPress = vi.fn();
			await render(Timeline, {
				sections: sections([
					'today',
					[
						event({
							detail: { kind: 'breastfeed', durationMinutes: 25, leftMinutes: 15, rightMinutes: 10 }
						})
					]
				]),
				onEventLongPress
			});

			await longPress('e1');

			expect(onEventLongPress).toHaveBeenCalledExactlyOnceWith(TODAY_E1);
		});

		it('retains long-press-to-delete on a vitamin D row', async () => {
			const onEventLongPress = vi.fn();
			await render(Timeline, {
				sections: sections(['today', [event({ detail: { kind: 'vitaminD', drops: 5 } })]]),
				onEventLongPress
			});

			await longPress('e1');

			expect(onEventLongPress).toHaveBeenCalledExactlyOnceWith(TODAY_E1);
		});
	});

	describe('gestures', () => {
		it('reports a tap as a tap, with the event kind the caller needs to route on', async () => {
			const onEventTap = vi.fn();
			await render(Timeline, {
				sections: sections([
					'today',
					[event({ detail: { kind: 'diaper', diaperType: 'pee', size: 'small' } })]
				]),
				onEventTap
			});

			tap('e1');

			expect(onEventTap).toHaveBeenCalledExactlyOnceWith('e1', 'diaper');
		});

		it('reports a held press as a long press, not as a tap', async () => {
			const onEventTap = vi.fn();
			const onEventLongPress = vi.fn();
			await render(Timeline, {
				sections: sections(['today', [event()]]),
				onEventTap,
				onEventLongPress
			});

			await longPress('e1');

			expect(onEventLongPress).toHaveBeenCalledExactlyOnceWith(TODAY_E1);
			expect(onEventTap).not.toHaveBeenCalled();
		});

		// A drag-to-scroll that starts on a row: touch pointer events implicitly capture to their
		// start element, so `pointerleave` never fires and the movement is the only signal.
		it('treats a drag past the tolerance as neither a tap nor a long press', async () => {
			const onEventTap = vi.fn();
			const onEventLongPress = vi.fn();
			await render(Timeline, {
				sections: sections(['today', [event()]]),
				onEventTap,
				onEventLongPress
			});

			row('e1').dispatchEvent(pointer('pointerdown', 0, 0));
			row('e1').dispatchEvent(pointer('pointermove', 0, 40));
			await new Promise((resolve) => setTimeout(resolve, 600));
			row('e1').dispatchEvent(pointer('pointerup', 0, 40));

			expect(onEventLongPress).not.toHaveBeenCalled();
			expect(onEventTap).not.toHaveBeenCalled();
		});

		it('tolerates the few px of jitter a real finger produces during a tap', async () => {
			const onEventTap = vi.fn();
			await render(Timeline, { sections: sections(['today', [event()]]), onEventTap });

			row('e1').dispatchEvent(pointer('pointerdown', 0, 0));
			row('e1').dispatchEvent(pointer('pointermove', 3, 4));
			row('e1').dispatchEvent(pointer('pointerup', 3, 4));

			expect(onEventTap).toHaveBeenCalledExactlyOnceWith('e1', 'bottle');
		});

		it('cancels a pending long press when the pointer leaves the row', async () => {
			const onEventLongPress = vi.fn();
			await render(Timeline, { sections: sections(['today', [event()]]), onEventLongPress });

			row('e1').dispatchEvent(pointer('pointerdown'));
			row('e1').dispatchEvent(new PointerEvent('pointerleave', { bubbles: false }));
			await new Promise((resolve) => setTimeout(resolve, 600));

			expect(onEventLongPress).not.toHaveBeenCalled();
		});
	});

	describe('a session listed in both sections', () => {
		// 22:00 -> 06:00 Stockholm across the 07-30/07-31 midnight.
		const overnight = event({
			at: '2026-07-30T20:00:00Z',
			endedAt: '2026-07-31T04:00:00Z',
			detail: { kind: 'sleep', durationMinutes: 480 },
			dayMinutes: 360
		});
		const both = sections(
			['today', [overnight]],
			['yesterday', [{ ...overnight, dayMinutes: 120 }]]
		);
		const YESTERDAY_E1 = { sectionId: 'yesterday', eventId: 'e1' } as const;

		afterEach(() => {
			setLocale('en');
		});

		/** The previous-day note of a rendered row, or null when it has none. */
		function marker(sectionId: TimelineSection['id']): HTMLElement | null {
			return row('e1', sectionId).querySelector<HTMLElement>('.timeline-time-marker');
		}

		it('marks which way each copy crosses midnight, keeping the full range and duration', async () => {
			const screen = await render(Timeline, { sections: both });

			// The range itself is unchanged on both copies; each carries its own direction's note.
			expect(screen.getByText('22:00–06:00').elements()).toHaveLength(2);
			expect(marker('today')?.textContent).toBe('prev. day');
			expect(marker('yesterday')?.textContent).toBe('into today');
			expect(row('e1', 'today').textContent).toContain('8h');
			expect(row('e1', 'yesterday').textContent).toContain('8h');
		});

		// The day's totals count only this share, so without it the row's 8h and the totals disagree.
		it('leads each copy with its day’s share, keeping the full length alongside', async () => {
			await render(Timeline, { sections: both });

			const description = (id: TimelineSection['id']) =>
				row('e1', id).querySelector('.timeline-description')?.textContent;
			expect(description('today')).toBe('6h (8h)');
			expect(description('yesterday')).toBe('2h (8h)');
		});

		// A separate element, not a suffix on the range: inline, it made the shared no-wrap time
		// column wide enough to squeeze every description in the section on a 320px screen.
		it('renders the note as its own line beneath the range, not inside it', async () => {
			await render(Timeline, { sections: both });

			const range = row('e1', 'today').querySelector<HTMLElement>('.timeline-time-range');
			const note = marker('today');
			expect(range?.textContent).toBe('22:00–06:00');
			expect(note).not.toBeNull();
			expect(range?.contains(note)).toBe(false);
			expect(note!.getBoundingClientRect().top).toBeGreaterThanOrEqual(
				range!.getBoundingClientRect().bottom
			);
		});

		it('marks the previous-day start in Swedish', async () => {
			setLocale('sv');
			await render(Timeline, { sections: both });

			expect(marker('today')?.textContent).toBe('dagen innan');
			expect(marker('yesterday')?.textContent).toBe('till idag');
		});

		// A running session has the narrowest range ("22:00 –"), and Swedish the longest note — the
		// combination most likely to push the column wider than the time range needs.
		it('never widens the time column beyond the range', async () => {
			setLocale('sv');
			const running = { ...overnight, endedAt: null };
			await render(Timeline, { sections: sections(['today', [running]]) });

			const column = row('e1').querySelector<HTMLElement>('.timeline-time')!;
			const range = column.querySelector<HTMLElement>('.timeline-time-range')!;
			const textWidth = document.createRange();
			textWidth.selectNodeContents(range);
			expect(marker('today')).not.toBeNull();
			expect(column.getBoundingClientRect().width).toBeLessThanOrEqual(
				Math.ceil(textWidth.getBoundingClientRect().width) + 1
			);
		});

		it('opens the delete confirmation only on the copy it was raised for', async () => {
			await render(Timeline, { sections: both, deleteConfirmRow: YESTERDAY_E1 });

			expect(row('e1', 'yesterday').textContent).toContain('Delete this event?');
			expect(row('e1', 'today').textContent).not.toContain('Delete this event?');
		});

		it('shows the in-flight delete only on the copy being deleted', async () => {
			const screen = await render(Timeline, {
				sections: both,
				deleteConfirmRow: YESTERDAY_E1,
				deletePendingRow: YESTERDAY_E1
			});

			await expect.element(screen.getByRole('button', { name: 'Deleting…' })).toBeDisabled();
			expect(screen.getByRole('button', { name: 'Deleting…' }).elements()).toHaveLength(1);
		});

		it('reports a long press with the section of the copy that was held', async () => {
			const onEventLongPress = vi.fn();
			await render(Timeline, { sections: both, onEventLongPress });

			row('e1', 'yesterday').dispatchEvent(pointer('pointerdown'));
			await new Promise((resolve) => setTimeout(resolve, 600));
			row('e1', 'yesterday').dispatchEvent(pointer('pointerup'));

			expect(onEventLongPress).toHaveBeenCalledExactlyOnceWith(YESTERDAY_E1);
		});

		it('treats a press on the other copy as outside the confirming row', async () => {
			const onCancelDelete = vi.fn();
			await render(Timeline, { sections: both, deleteConfirmRow: YESTERDAY_E1, onCancelDelete });

			row('e1', 'today').dispatchEvent(pointer('pointerdown'));

			expect(onCancelDelete).toHaveBeenCalledOnce();
		});
	});

	describe('delete confirmation', () => {
		const confirming = {
			sections: sections(['today', [event()]]),
			deleteConfirmRow: TODAY_E1
		};

		it('replaces the row details with the prompt only on the confirming row', async () => {
			const screen = await render(Timeline, {
				sections: sections(['today', [event({ id: 'e1' }), event({ id: 'e2' })]]),
				deleteConfirmRow: TODAY_E1
			});

			await expect.element(screen.getByText('Delete this event?')).toBeInTheDocument();
			expect(screen.getByRole('button', { name: 'Delete' }).elements()).toHaveLength(1);
		});

		it('calls onConfirmDelete with the row’s section and id', async () => {
			const onConfirmDelete = vi.fn();
			const screen = await render(Timeline, { ...confirming, onConfirmDelete });

			await screen.getByRole('button', { name: 'Delete' }).click();

			expect(onConfirmDelete).toHaveBeenCalledExactlyOnceWith(TODAY_E1);
		});

		it('calls onCancelDelete from the Cancel button', async () => {
			const onCancelDelete = vi.fn();
			const screen = await render(Timeline, { ...confirming, onCancelDelete });

			await screen.getByRole('button', { name: 'Cancel' }).click();

			expect(onCancelDelete).toHaveBeenCalledOnce();
		});

		it('dismisses the confirmation when the pointer lands outside the row', async () => {
			const onCancelDelete = vi.fn();
			await render(Timeline, {
				sections: sections(['today', [event({ id: 'e1' }), event({ id: 'e2' })]]),
				deleteConfirmRow: TODAY_E1,
				onCancelDelete
			});

			// Another row counts as outside — this is why the listener is on the window rather than
			// on a backdrop element.
			row('e2').dispatchEvent(pointer('pointerdown'));

			expect(onCancelDelete).toHaveBeenCalledOnce();
		});

		it('does not dismiss when the pointer lands on the confirm buttons themselves', async () => {
			const onCancelDelete = vi.fn();
			const screen = await render(Timeline, { ...confirming, onCancelDelete });

			// The buttons live *inside* the confirming row, so a containment check that got the
			// direction wrong would cancel the confirmation on the way to pressing Delete.
			screen
				.getByRole('button', { name: 'Delete' })
				.element()
				.dispatchEvent(pointer('pointerdown'));

			expect(onCancelDelete).not.toHaveBeenCalled();
		});

		it('swallows taps on other rows while a confirmation is open', async () => {
			const onEventTap = vi.fn();
			await render(Timeline, {
				sections: sections(['today', [event({ id: 'e1' }), event({ id: 'e2' })]]),
				deleteConfirmRow: TODAY_E1,
				onEventTap
			});

			tap('e2');

			expect(onEventTap).not.toHaveBeenCalled();
		});

		it('disables both buttons and swaps the label while the delete is in flight', async () => {
			const screen = await render(Timeline, {
				...confirming,
				deletePendingRow: TODAY_E1
			});

			await expect.element(screen.getByRole('button', { name: 'Deleting…' })).toBeDisabled();
			await expect.element(screen.getByRole('button', { name: 'Cancel' })).toBeDisabled();
		});
	});

	describe('grouped sleeps', () => {
		const sleep = (id: string, at: string, endedAt: string, minutes: number) =>
			event({
				id,
				at,
				endedAt,
				detail: { kind: 'sleep', durationMinutes: minutes },
				dayMinutes: minutes
			});
		const grouped = () =>
			sections([
				'today',
				[
					sleep('s2', '2026-07-31T13:25:00Z', '2026-07-31T13:40:00Z', 15),
					sleep('s1', '2026-07-31T13:00:00Z', '2026-07-31T13:15:00Z', 15),
					event()
				]
			]);

		it('shows one row with the merged range and real sleep total, expandable to the segments', async () => {
			await render(Timeline, { sections: grouped() });
			expect(document.querySelector('[data-event-id="s1"]')).toBeNull();
			const toggle = document.querySelector<HTMLButtonElement>('.timeline-group-toggle');
			expect(toggle?.textContent).toContain('30');
			expect(toggle?.getAttribute('aria-expanded')).toBe('false');
			toggle?.click();
			await expect.poll(() => document.querySelector('[data-event-id="s1"]')).not.toBeNull();
			expect(document.querySelector('[data-event-id="s2"]')).not.toBeNull();
		});

		it('marks a group that started the day before', async () => {
			await render(Timeline, {
				sections: sections([
					'today',
					[
						sleep('s2', '2026-07-30T23:25:00Z', '2026-07-31T01:00:00Z', 95),
						sleep('s1', '2026-07-30T21:00:00Z', '2026-07-30T23:15:00Z', 135)
					]
				])
			});
			const group = document.querySelector<HTMLElement>('[data-group-id="s2"]');
			expect(group?.querySelector('.timeline-time-marker')?.textContent).toBe('prev. day');
		});
	});
});
