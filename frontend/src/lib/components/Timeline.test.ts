import { describe, expect, it, vi } from 'vitest';
import { render } from 'vitest-browser-svelte';
import Timeline from './Timeline.svelte';
import type { TimelineSection } from '#lib/today-view-model.js';
import type { TimelineEvent } from '#lib/types.js';

function event(overrides: Partial<TimelineEvent> = {}): TimelineEvent {
	return {
		id: 'e1',
		at: '2026-07-31T10:05:00Z',
		endedAt: '2026-07-31T10:05:00Z',
		detail: { kind: 'bottle', amountMl: 90 },
		loggedByInitial: 'A',
		...overrides
	};
}

function sections(...defs: [TimelineSection['id'], TimelineEvent[]][]): TimelineSection[] {
	return defs.map(([id, events]) => ({ id, events }));
}

/** The rendered row for an event id. Rows carry `data-event-id` for exactly this reason — they have
 *  no accessible name of their own, being a grid of time/icon/description/avatar. */
function row(eventId: string): HTMLElement {
	const element = document.querySelector<HTMLElement>(`[data-event-id="${eventId}"]`);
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

			expect(onEventLongPress).toHaveBeenCalledExactlyOnceWith('e1');
		});

		it('retains long-press-to-delete on a vitamin D row', async () => {
			const onEventLongPress = vi.fn();
			await render(Timeline, {
				sections: sections(['today', [event({ detail: { kind: 'vitaminD', drops: 5 } })]]),
				onEventLongPress
			});

			await longPress('e1');

			expect(onEventLongPress).toHaveBeenCalledExactlyOnceWith('e1');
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

			expect(onEventLongPress).toHaveBeenCalledExactlyOnceWith('e1');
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

	describe('delete confirmation', () => {
		const confirming = {
			sections: sections(['today', [event()]]),
			deleteConfirmEventId: 'e1'
		};

		it('replaces the row details with the prompt only on the confirming row', async () => {
			const screen = await render(Timeline, {
				sections: sections(['today', [event({ id: 'e1' }), event({ id: 'e2' })]]),
				deleteConfirmEventId: 'e1'
			});

			await expect.element(screen.getByText('Delete this event?')).toBeInTheDocument();
			expect(screen.getByRole('button', { name: 'Delete' }).elements()).toHaveLength(1);
		});

		it('calls onConfirmDelete with the row id', async () => {
			const onConfirmDelete = vi.fn();
			const screen = await render(Timeline, { ...confirming, onConfirmDelete });

			await screen.getByRole('button', { name: 'Delete' }).click();

			expect(onConfirmDelete).toHaveBeenCalledExactlyOnceWith('e1');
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
				deleteConfirmEventId: 'e1',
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
				deleteConfirmEventId: 'e1',
				onEventTap
			});

			tap('e2');

			expect(onEventTap).not.toHaveBeenCalled();
		});

		it('disables both buttons and swaps the label while the delete is in flight', async () => {
			const screen = await render(Timeline, {
				...confirming,
				deletePendingEventId: 'e1'
			});

			await expect.element(screen.getByRole('button', { name: 'Deleting…' })).toBeDisabled();
			await expect.element(screen.getByRole('button', { name: 'Cancel' })).toBeDisabled();
		});
	});
});
