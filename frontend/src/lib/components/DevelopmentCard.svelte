<script lang="ts">
	import { t } from '#lib/i18n/state.svelte.js';
	import type { NoteState } from '#lib/development-notes.js';
	import type { LeapState } from '#lib/leap-schedule.js';

	interface Props {
		/** The week note current for this baby, already chosen by `currentNote` — this picks nothing. */
		note: NoteState | null;
		/** The leap worth annotating it with, already chosen by `cardLeap`. Null on most days. */
		leap: LeapState | null;
		onopen: () => void;
	}

	let { note, leap, onopen }: Props = $props();

	// `$derived.by` rather than a bare `$derived`: `note` is a nullable prop, and a top-level
	// `$derived` narrows it to `never` — the trap documented on the Today route.
	const entry = $derived.by(() => {
		const current = note;
		if (!current) return null;
		const notes = t().development.notes;
		return notes[current.note.key as keyof typeof notes];
	});

	const label = $derived.by(() => {
		const current = note;
		if (!current) return '';
		// From the entry's own unit and value, never from `formatBabyAge` — the catalogue counts mean
		// months and the header counts calendar ones, so deriving this twice would let the block read
		// "Månad 14" beside a header saying "13 månader".
		return current.note.unit === 'week'
			? t().development.weekLabel(current.note.value)
			: t().development.monthLabel(current.note.value);
	});

	// The leap line's timing, reusing the leap card's own strings: `daysUntilStart` goes negative
	// once the window has opened, which is what separates the two cases.
	const leapTiming = $derived.by(() => {
		const current = leap;
		if (!current) return '';
		const card = t().leaps.card;
		if (current.daysUntilStart > 0) return card.startsInDays(current.daysUntilStart);
		if (current.daysUntilStart === 0) return card.startsToday;
		return card.startedDaysAgo(-current.daysUntilStart);
	});
</script>

<!--
	One line, two when a leap qualifies, and nothing at all when neither does. The note body is
	deliberately absent: this is a headline and a link, and the sentences are the reason to tap
	through. Letting them creep back in here is how the block grows into the 140px card it replaced.
-->
{#if note || leap}
	<button type="button" class="development" onclick={onopen} aria-label={t().development.blockAria}>
		{#if entry}
			<span class="line">
				<span class="label">{label}</span>
				<span class="name">{entry.name}</span>
				<span class="chevron" aria-hidden="true">›</span>
			</span>
		{/if}

		{#if leap}
			<span class="leap">
				<span class="leap-number">{t().leaps.numbered(leap.number)}</span>
				<span class="leap-timing">{leapTiming}</span>
			</span>
		{/if}
	</button>
{/if}

<style>
	.development {
		width: 100%;
		background: var(--color-surface-alt);
		border: none;
		border-radius: 18px;
		padding: 11px 13px;
		display: flex;
		flex-direction: column;
		gap: 3px;
		text-align: left;
		font-family: inherit;
		cursor: pointer;
	}

	.line {
		display: flex;
		align-items: baseline;
		gap: 8px;
		width: 100%;
	}

	.label {
		font-size: 11px;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.05em;
		color: var(--color-sage);
		flex: 0 0 auto;
	}

	/* Truncates rather than wraps: a second line would make this the two-line card it is not, so the
	   catalogue's names are held to a length that fits instead (`MAX_NOTE_NAME_LENGTH`). */
	.name {
		font-size: 14px;
		font-weight: 600;
		color: var(--color-text-primary);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}

	.chevron {
		margin-left: auto;
		flex: 0 0 auto;
		color: var(--color-text-tertiary);
		font-size: 13px;
	}

	.leap {
		display: flex;
		align-items: baseline;
		gap: 6px;
		font-size: 12px;
		color: var(--color-text-secondary);
	}

	.leap-number {
		font-size: 10.5px;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.05em;
	}
</style>
