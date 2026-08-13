<script lang="ts">
	import Avatar from '#lib/components/Avatar.svelte';
	import SleepIcon from '#lib/components/icons/SleepIcon.svelte';
	import BottleIcon from '#lib/components/icons/BottleIcon.svelte';
	import DiaperIcon from '#lib/components/icons/DiaperIcon.svelte';
	import BreastIcon from '#lib/components/icons/BreastIcon.svelte';
	import VitaminDIcon from '#lib/components/icons/VitaminDIcon.svelte';
	import { formatEventDescription, formatEventTime } from '#lib/format.js';
	import type { TimelineSection } from '#lib/today-view-model.js';
	import type { EventDetail } from '#lib/types.js';
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		sections: TimelineSection[];
		/** The row currently showing its delete confirmation, or `null`. Owned by the caller: the
		 *  confirmation is one step of a delete that the caller finishes, so splitting the state
		 *  across the boundary would leave two half-machines. */
		deleteConfirmEventId?: string | null;
		/** The row whose delete is in flight — disables both confirm buttons and swaps the label. */
		deletePendingEventId?: string | null;
		/** A completed tap (short press, no drag): open this event for editing. */
		onEventTap?: (eventId: string, kind: EventDetail['kind']) => void;
		/** A completed long press: the caller should set `deleteConfirmEventId` to this row. */
		onEventLongPress?: (eventId: string) => void;
		/** Cancel pressed, or a pointer landed outside the confirming row. */
		onCancelDelete?: () => void;
		onConfirmDelete?: (eventId: string) => void;
	}

	let {
		sections,
		deleteConfirmEventId = null,
		deletePendingEventId = null,
		onEventTap,
		onEventLongPress,
		onCancelDelete,
		onConfirmDelete
	}: Props = $props();

	const LONG_PRESS_MS = 500;
	// A scroll/flick often keeps the touch over the same row the whole gesture (touch pointer
	// events implicitly capture to their start element, so pointerleave never fires) — without
	// this, any small drag-to-scroll that starts on a row reads as a tap and opens Edit.
	const TAP_MOVE_TOLERANCE_PX = 10;

	let longPressTrackingEventId = $state<string | null>(null);
	let longPressTimer: ReturnType<typeof setTimeout> | null = null;
	let pointerStartX = 0;
	let pointerStartY = 0;

	function sectionHeading(id: TimelineSection['id']): string {
		return id === 'today' ? t().today.timeline.heading : t().today.timeline.yesterdayHeading;
	}

	function eventIconBackground(kind: EventDetail['kind']): string {
		switch (kind) {
			case 'bottle':
			case 'breastfeed':
				return 'rgba(227,160,114,0.18)';
			case 'sleep':
				return 'rgba(143,184,168,0.18)';
			case 'vitaminD':
				return 'rgba(201,155,214,0.18)';
			default:
				return 'rgba(255,255,255,0.08)';
		}
	}

	function clearLongPressTimer(): void {
		if (longPressTimer) {
			clearTimeout(longPressTimer);
			longPressTimer = null;
		}
	}

	function handleRowPointerDown(eventId: string, event: PointerEvent): void {
		if (deletePendingEventId || deleteConfirmEventId) return;
		clearLongPressTimer();
		longPressTrackingEventId = eventId;
		pointerStartX = event.clientX;
		pointerStartY = event.clientY;
		longPressTimer = setTimeout(() => {
			if (longPressTrackingEventId !== eventId) return;
			longPressTrackingEventId = null;
			longPressTimer = null;
			onEventLongPress?.(eventId);
		}, LONG_PRESS_MS);
	}

	function handleRowPointerMove(eventId: string, event: PointerEvent): void {
		if (longPressTrackingEventId !== eventId) return;
		const dx = event.clientX - pointerStartX;
		const dy = event.clientY - pointerStartY;
		if (Math.hypot(dx, dy) > TAP_MOVE_TOLERANCE_PX) cancelRowLongPress(eventId);
	}

	function cancelRowLongPress(eventId: string): void {
		if (longPressTrackingEventId !== eventId) return;
		longPressTrackingEventId = null;
		clearLongPressTimer();
	}

	function handleRowPointerUp(eventId: string, kind: EventDetail['kind']): void {
		// Still tracking means the long-press timer never fired and no drag cancelled it — so this
		// was a tap. A released long press has already cleared the tracking id.
		const wasTrackingLongPress = longPressTrackingEventId === eventId;
		cancelRowLongPress(eventId);
		if (!wasTrackingLongPress || deletePendingEventId || deleteConfirmEventId) return;
		onEventTap?.(eventId, kind);
	}

	$effect(() => {
		return () => clearLongPressTimer();
	});

	// Tap-anywhere-else dismisses the confirmation. Bound to the window rather than to a backdrop
	// element so it also catches a tap on another timeline row. Resolved by walking up from the
	// target to its own row, so a tap on the confirm buttons — which live *inside* the confirming
	// row — doesn't immediately cancel what it just pressed.
	$effect(() => {
		const handlePointerDown = (event: PointerEvent) => {
			const activeDeleteId = deleteConfirmEventId;
			if (!activeDeleteId) return;
			const target = event.target;
			if (!(target instanceof Element)) return;
			if (target.closest('[data-event-id]')?.getAttribute('data-event-id') !== activeDeleteId) {
				onCancelDelete?.();
			}
		};

		window.addEventListener('pointerdown', handlePointerDown);
		return () => window.removeEventListener('pointerdown', handlePointerDown);
	});
</script>

{#each sections as section (section.id)}
	<div class="timeline">
		<div class="timeline-header">
			<span class="timeline-title">{sectionHeading(section.id)}</span>
		</div>
		<div class="timeline-list">
			{#each section.events as event (event.id)}
				<div
					class="timeline-row"
					role="listitem"
					data-event-id={event.id}
					onpointerdown={(e) => handleRowPointerDown(event.id, e)}
					onpointermove={(e) => handleRowPointerMove(event.id, e)}
					onpointerup={() => handleRowPointerUp(event.id, event.detail.kind)}
					onpointerleave={() => cancelRowLongPress(event.id)}
					onpointercancel={() => cancelRowLongPress(event.id)}
				>
					<span class="timeline-time">{formatEventTime(event)}</span>
					<div class="timeline-icon" style:background={eventIconBackground(event.detail.kind)}>
						{#if event.detail.kind === 'sleep'}
							<SleepIcon size={14} />
						{:else if event.detail.kind === 'breastfeed'}
							<BreastIcon size={14} color="var(--color-peach)" />
						{:else if event.detail.kind === 'bottle'}
							<BottleIcon size={14} />
						{:else if event.detail.kind === 'vitaminD'}
							<VitaminDIcon size={14} />
						{:else}
							<DiaperIcon size={14} />
						{/if}
					</div>
					{#if deleteConfirmEventId === event.id}
						<div class="timeline-confirm">
							<span class="timeline-confirm-label">{t().today.timeline.confirmDeletePrompt}</span>
							<div class="timeline-confirm-actions">
								<button
									type="button"
									class="timeline-confirm-button"
									onclick={() => onCancelDelete?.()}
									disabled={deletePendingEventId === event.id}
								>
									{t().today.timeline.cancelDelete}
								</button>
								<button
									type="button"
									class="timeline-confirm-button danger"
									onclick={() => onConfirmDelete?.(event.id)}
									disabled={deletePendingEventId === event.id}
								>
									{deletePendingEventId === event.id
										? t().today.timeline.deleting
										: t().today.timeline.confirmDelete}
								</button>
							</div>
						</div>
					{:else}
						<span class="timeline-description">{formatEventDescription(event.detail)}</span>
						<Avatar
							initial={event.loggedByInitial}
							size={22}
							background="#34383c"
							fontSize={10.5}
						/>
					{/if}
				</div>
			{/each}
		</div>
	</div>
{/each}

<style>
	.timeline-header {
		display: flex;
		align-items: center;
		justify-content: space-between;
		margin-bottom: 10px;
	}

	.timeline-title {
		font-size: 17px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	/* The grid lives here, on the list, so all rows share one set of column tracks and the time
	   column can size to its own content (`auto`) while staying aligned across rows. A per-row grid
	   would have to hard-code that width in px — and the right number depends on whether the
	   remote-loaded Inter or a system fallback is rendering. */
	/* The column gutter is declared here rather than on the row: in a subgridded axis the gutters
	   come from the parent grid, and whether a subgrid's own `gap` may override that is the one
	   part of the spec worth not betting on. Setting it on the parent is correct either way. */
	.timeline-list {
		display: grid;
		grid-template-columns: auto 26px minmax(0, 1fr) 22px;
		column-gap: 8px;
	}

	/* `subgrid` keeps the row a real box — border, padding and pointer handlers all still work —
	   while its columns come from the list above, so every row puts its start time and icon on the
	   same x regardless of how long each row's details text is. */
	.timeline-row {
		display: grid;
		grid-column: 1 / -1;
		grid-template-columns: subgrid;
		align-items: center;
		padding: 10px 0;
		border-bottom: 1px solid rgba(255, 255, 255, 0.06);
		user-select: none;
		-webkit-user-select: none;
		touch-action: manipulation;
	}

	.timeline-row:last-child {
		border-bottom: none;
	}

	/* Tabular figures keep the two clock times from shifting against each other as digits change,
	   so the `auto` column above doesn't resize as the timeline updates. */
	.timeline-time {
		font-size: 12.5px;
		color: var(--color-text-tertiary);
		font-variant-numeric: tabular-nums;
		white-space: nowrap;
	}

	.timeline-icon {
		width: 26px;
		height: 26px;
		border-radius: 999px;
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.timeline-description {
		font-size: 14.5px;
		color: #e5e3df;
		min-width: 0;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	/* Replaces the description and the avatar both, so it has to span their two columns — under
	   the grid an unspanned confirm block would squeeze into the description column alone. */
	.timeline-confirm {
		grid-column: 3 / -1;
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 10px;
	}

	.timeline-confirm-label {
		font-size: 13px;
		color: var(--color-text-secondary);
	}

	.timeline-confirm-actions {
		display: flex;
		gap: 8px;
	}

	.timeline-confirm-button {
		border: 1px solid rgba(255, 255, 255, 0.2);
		background: transparent;
		color: var(--color-text-primary);
		border-radius: var(--radius-pill);
		padding: 4px 10px;
		font-size: 12px;
		font-weight: 600;
		cursor: pointer;
	}

	.timeline-confirm-button:disabled {
		opacity: 0.6;
		cursor: default;
	}

	.timeline-confirm-button.danger {
		border-color: var(--color-danger);
		color: var(--color-danger);
	}
</style>
