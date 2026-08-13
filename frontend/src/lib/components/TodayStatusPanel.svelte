<script lang="ts">
	import StatusTile from './StatusTile.svelte';
	import SleepIcon from './icons/SleepIcon.svelte';
	import MoonIcon from './icons/MoonIcon.svelte';
	import BottleIcon from './icons/BottleIcon.svelte';
	import BreastIcon from './icons/BreastIcon.svelte';
	import DiaperIcon from './icons/DiaperIcon.svelte';
	import VitaminDIcon from './icons/VitaminDIcon.svelte';
	import { formatClockTime } from '#lib/format.js';
	import { t } from '#lib/i18n/state.svelte.js';
	import type { VitaminDSummary } from '#lib/events.js';
	import type { TileStatus, TrackedKind } from '#lib/today-view-model.js';
	import type { FeedDetail } from '#lib/types.js';

	interface Props {
		/** Which tiles to render, in render order — from `enabledTileKinds()`, which owns both the
		 *  household's toggles and the running-session exception to them. The panel renders what it
		 *  is given and asks no questions; an empty list renders no grid at all. */
		kinds: TrackedKind[];
		sleep: TileStatus;
		feed: TileStatus;
		diaper: TileStatus;
		/** Whether a sleep session is currently running — swaps the tile to "stop" mode (live sage
		 *  fill, `MoonIcon`) instead of "start". */
		sleepActive: boolean;
		sleepPending: boolean;
		/** The method of the feed the tile is reporting, which picks its icon — so the value text
		 *  never has to spell out "Bottle 90 ml" / "Breast · L10/R8" in half a row. */
		feedKind: FeedDetail['kind'];
		/** Whether a breastfeed session is currently running. Fills the tile sage, the same way
		 *  `sleepActive` does — a live feed should read like a live sleep. */
		feedActive: boolean;
		onSleepAction: () => void;
		onFeedAction: () => void;
		onDiaperAction: () => void;
		/** The requested Stockholm date's dose, or `null` when not yet given — the cell's own
		 *  taken/untaken rendering is decided here, not by the caller. */
		vitaminD: VitaminDSummary | null;
		vitaminDPending: boolean;
		vitaminDError?: string;
		onLogVitaminD: () => void;
		/** Whether today's dose is still untaken and the Stockholm clock has reached the warning
		 *  hour (`isVitaminDLate` in `today-view-model.ts`). Required, not defaulted: the route
		 *  computes it (it owns `now`), and an omitted prop is a `svelte-check` error rather than a
		 *  silently-false warning. */
		vitaminDLate: boolean;
		/** Whether yesterday logged at least one event and none of them was a vitamin D dose
		 *  (`missedVitaminDYesterday`). Same required-prop reasoning as `vitaminDLate`. */
		vitaminDMissedYesterday: boolean;
		online: boolean;
	}

	let {
		kinds,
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
		vitaminDLate,
		vitaminDMissedYesterday,
		online
	}: Props = $props();

	// Offline blocks *starting* a timer, never stopping one already running (mvp.md §12.3) — the
	// same rule the old quick-action row enforced, now owned by the tile itself.
	const sleepDisabled = $derived(!online && !sleepActive);
	// The cell is the write path itself (no separate confirm step), so offline and "already
	// posting" both block a second tap the same way.
	const vitaminDDisabled = $derived(!online || vitaminDPending);

	// Both guarded by `!vitaminD` here too, even though the predicates already imply it
	// (`isVitaminDLate`/`missedVitaminDYesterday` in `today-view-model.ts`) — defense in depth so a
	// caller passing a stale `true` while the dose is taken can never warn or tap-disable a cell
	// that has to stay inert (AC3).
	const vitaminDWarningActive = $derived(!vitaminD && vitaminDLate);
	const vitaminDNoteActive = $derived(!vitaminD && vitaminDMissedYesterday);

	/** The vitamin D cell's value/meta pair, built here so the tile stays as shape-agnostic as it is
	 *  for the other three. Once taken, the dose's clock time takes the meta slot (where every other
	 *  tile puts its time) and the caregiver's name the value slot — falling back to the bare time
	 *  as the value when no name came back.
	 *
	 *  The "missed yesterday" note is computed *outside* the `vitaminDPending` branch below, unlike
	 *  the value copy, so it survives the brief `Logging…` frame instead of disappearing and
	 *  reappearing around it (spec.md's "independent of `pending`" edge case). */
	const vitaminDStatus = $derived.by((): TileStatus => {
		const meta = vitaminDNoteActive ? t().today.vitaminDTile.missedYesterdayNote : undefined;
		if (vitaminDPending) return { value: t().today.vitaminDTile.pending, meta };
		if (!vitaminD) return { value: t().today.vitaminDTile.untaken, meta };
		const at = formatClockTime(vitaminD.at);
		return vitaminD.loggedByName ? { value: vitaminD.loggedByName, meta: at } : { value: at };
	});
</script>

<!-- 2×2 rather than a row of three plus a full-width strip: the same four entry points in about a
     third less height, and vitamin D becomes a peer instead of a banner. A household that tracks
     fewer kinds gets fewer tiles — an odd count makes the last one span the full width instead of
     leaving a ragged hole (`:last-child:nth-child(odd)` below), so 1 and 3 read as deliberate
     layouts rather than a 2×2 with something missing. The whole grid is dropped when nothing is
     tracked; an empty grid box would be a container for a hole. -->
{#if kinds.length > 0}
	<div class="status-grid">
		{#each kinds as kind (kind)}
			{#if kind === 'sleep'}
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
			{:else if kind === 'feed'}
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
			{:else if kind === 'diaper'}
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
			{:else}
				<!-- Taken passes no `onclick` at all, so the tile renders as a plain div: there is no
				     toggle-off (the correction path is delete-and-relog from the timeline), and a
				     disabled button would still claim to be one. -->
				<StatusTile
					label={t().today.vitaminDTile.label}
					value={vitaminDStatus.value}
					meta={vitaminDStatus.meta}
					disabled={vitaminDDisabled}
					pending={vitaminDPending}
					warning={vitaminDWarningActive ? t().today.vitaminDTile.lateWarning : undefined}
					onclick={vitaminD ? undefined : onLogVitaminD}
				>
					{#snippet icon()}
						<VitaminDIcon
							size={16}
							color={vitaminDWarningActive ? 'var(--color-warning)' : undefined}
						/>
					{/snippet}
				</StatusTile>
			{/if}
		{/each}
	</div>
{/if}

<!-- Outside the grid guard: a failed vitamin D write still has to surface even if the tile that
     started it was toggled away in another tab mid-request. -->
{#if vitaminDError}
	<p role="alert" class="vitamin-d-error">{vitaminDError}</p>
{/if}

<style>
	.status-grid {
		display: grid;
		grid-template-columns: repeat(2, 1fr);
		gap: 10px;
	}

	/* An odd tile count leaves the final tile alone on its row; span it rather than leaving a gap.
	   `:last-child:nth-child(odd)` is true for the 1st, 3rd, … tile *only when it is also last*, so
	   a full 2×2 is untouched. `:global` because the tile is a child component's root element. */
	.status-grid > :global(:last-child:nth-child(odd)) {
		grid-column: 1 / -1;
	}

	.vitamin-d-error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
