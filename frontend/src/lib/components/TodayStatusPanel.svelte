<script lang="ts">
	import StatusTile from './StatusTile.svelte';
	import Spinner from './Spinner.svelte';
	import SleepIcon from './icons/SleepIcon.svelte';
	import MoonIcon from './icons/MoonIcon.svelte';
	import BottleIcon from './icons/BottleIcon.svelte';
	import BreastIcon from './icons/BreastIcon.svelte';
	import DiaperIcon from './icons/DiaperIcon.svelte';
	import VitaminDIcon from './icons/VitaminDIcon.svelte';
	import { formatClockTime } from '$lib/format';
	import { t } from '$lib/i18n/state.svelte';
	import type { VitaminDSummary } from '$lib/events';
	import type { TileStatus } from '$lib/today-view-model';
	import type { FeedDetail } from '$lib/types';

	interface Props {
		sleep: TileStatus;
		feed: TileStatus;
		diaper: TileStatus;
		/** Whether a sleep session is currently running — swaps the tile to "stop" mode (live sage
		 *  fill, `MoonIcon`) instead of "start". */
		sleepActive: boolean;
		sleepPending: boolean;
		/** The method of the feed the tile is reporting, which picks its icon — so the value text
		 *  never has to spell out "Bottle 90 ml" / "Breast · L10/R8" in a third of a row. */
		feedKind: FeedDetail['kind'];
		/** Whether a breastfeed session is currently running. Fills the tile sage, the same way
		 *  `sleepActive` does — a live feed should read like a live sleep. */
		feedActive: boolean;
		onSleepAction: () => void;
		onFeedAction: () => void;
		onDiaperAction: () => void;
		/** The requested Stockholm date's dose, or `null` when not yet given — the strip's own
		 *  taken/untaken rendering is decided here, not by the caller. */
		vitaminD: VitaminDSummary | null;
		vitaminDPending: boolean;
		vitaminDError?: string;
		onLogVitaminD: () => void;
		online: boolean;
	}

	let {
		sleep,
		feed,
		diaper,
		sleepActive,
		sleepPending,
		feedKind,
		feedActive,
		onSleepAction,
		onFeedAction,
		onDiaperAction,
		vitaminD,
		vitaminDPending,
		vitaminDError = '',
		onLogVitaminD,
		online
	}: Props = $props();

	// Offline blocks *starting* a timer, never stopping one already running (mvp.md §12.3) — the
	// same rule the old quick-action row enforced, now owned by the tile itself.
	const sleepDisabled = $derived(!online && !sleepActive);
	// The strip is the write path itself (no separate confirm step), so offline and "already
	// posting" both block a second tap the same way.
	const vitaminDDisabled = $derived(!online || vitaminDPending);
</script>

<div class="status-row">
	<StatusTile
		label={t().today.tiles.sleep}
		value={sleep.value}
		meta={sleep.meta}
		primary={sleepActive}
		disabled={sleepDisabled}
		pending={sleepPending}
		onclick={onSleepAction}
	>
		{#snippet icon()}
			{#if sleepActive}
				<MoonIcon size={16} color="var(--color-sage-text-on)" />
			{:else}
				<SleepIcon size={16} />
			{/if}
		{/snippet}
	</StatusTile>
	<StatusTile
		label={t().today.tiles.feed}
		value={feed.value}
		meta={feed.meta}
		primary={feedActive}
		onclick={onFeedAction}
	>
		{#snippet icon()}
			{#if feedKind === 'breastfeed'}
				<BreastIcon
					size={16}
					color={feedActive ? 'var(--color-sage-text-on)' : 'var(--color-sage)'}
				/>
			{:else}
				<BottleIcon size={16} />
			{/if}
		{/snippet}
	</StatusTile>
	<StatusTile
		label={t().today.tiles.diaper}
		value={diaper.value}
		meta={diaper.meta}
		onclick={onDiaperAction}
	>
		{#snippet icon()}
			<DiaperIcon size={16} />
		{/snippet}
	</StatusTile>
</div>

{#if vitaminD}
	<!-- Taken: no toggle-off (the correction path is delete-and-relog on the timeline, per the
	     spec), so this is a plain div, never a button — inert really means inert. -->
	<div class="vitamin-d-strip taken">
		<div class="vitamin-d-icon">
			<VitaminDIcon size={18} />
		</div>
		<div class="vitamin-d-text">
			<span class="vitamin-d-label">{t().today.vitaminDStrip.label}</span>
			<span class="vitamin-d-status">
				{vitaminD.loggedByName
					? t().today.vitaminDStrip.taken(formatClockTime(vitaminD.at), vitaminD.loggedByName)
					: formatClockTime(vitaminD.at)}
			</span>
		</div>
	</div>
{:else}
	<button
		type="button"
		class="vitamin-d-strip"
		class:pending={vitaminDPending}
		disabled={vitaminDDisabled}
		aria-busy={vitaminDPending}
		onclick={onLogVitaminD}
	>
		<div class="vitamin-d-icon">
			{#if vitaminDPending}
				<!-- Same in-place icon swap the status tiles use while a write is in flight, so the
				     strip's pending state reads as "working" rather than as "greyed out". -->
				<Spinner size={18} color="var(--color-lavender)" />
			{:else}
				<VitaminDIcon size={18} />
			{/if}
		</div>
		<div class="vitamin-d-text">
			<span class="vitamin-d-label">{t().today.vitaminDStrip.label}</span>
			<span class="vitamin-d-status">
				{vitaminDPending ? t().today.vitaminDStrip.pending : t().today.vitaminDStrip.untaken}
			</span>
		</div>
	</button>
{/if}

{#if vitaminDError}
	<p role="alert" class="vitamin-d-error">{vitaminDError}</p>
{/if}

<style>
	.status-row {
		display: flex;
		gap: 10px;
	}

	.vitamin-d-strip {
		display: flex;
		align-items: center;
		gap: 12px;
		width: 100%;
		background: var(--color-surface-alt);
		border: none;
		border-radius: 20px;
		padding: 14px 16px;
		text-align: left;
		cursor: pointer;
	}

	.vitamin-d-strip.taken {
		cursor: default;
	}

	.vitamin-d-strip:disabled {
		opacity: 0.5;
		cursor: default;
	}

	/* Mirrors `StatusTile`'s pending rule: a spinning icon at 50% opacity looks broken, not busy. */
	.vitamin-d-strip.pending:disabled {
		opacity: 0.85;
	}

	.vitamin-d-icon {
		width: 32px;
		height: 32px;
		border-radius: 999px;
		background: var(--color-lavender-tint-bg);
		display: flex;
		align-items: center;
		justify-content: center;
		flex-shrink: 0;
	}

	.vitamin-d-text {
		display: flex;
		flex-direction: column;
		gap: 2px;
		min-width: 0;
	}

	.vitamin-d-label {
		font-size: 10.5px;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	.vitamin-d-status {
		font-size: 14.5px;
		font-weight: 600;
		color: var(--color-text-primary);
	}

	.vitamin-d-error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
