import type { BreastSegment, BreastSideName } from '#lib/events.js';
import { fromDatetimeLocalValue, toDatetimeLocalValue } from '#lib/format.js';

/** An editor row. Both times are `datetime-local` input values (`YYYY-MM-DDTHH:mm`), not ISO —
 *  they are whatever is currently in the two inputs, including empty while a new row is half
 *  typed. */
export interface EditableSegment {
	side: BreastSideName;
	startedAt: string;
	endedAt: string;
}

/** Why a segment list can't be saved. `index` points at the offending row where one row is to
 *  blame, and is `null` for whole-list rules. */
export interface SegmentValidationError {
	rule: 'empty' | 'over-max' | 'incomplete' | 'ends-before-start' | 'overlapping';
	index: number | null;
}

/** Mirrors `EfEventService.MaxSegments`. */
export const MAX_SEGMENTS = 20;

/** The first rule the list breaks, or `null` when it is submittable.
 *
 *  This duplicates the service's checks so the screen can refuse a bad save without a round trip;
 *  the service stays authoritative. Rule *order* is deliberately identical to
 *  `EfEventService.ValidateSegments`, so a list that breaks several rules reports the same one on
 *  both sides and the caregiver never sees the error change on save.
 *
 *  Two of the service's six rules can't fail here: `side` is a two-valued toggle rather than free
 *  text, and a missing `endedAt` is caught as `incomplete` before it could be sent as null. */
export function validateSegments(segments: EditableSegment[]): SegmentValidationError | null {
	if (segments.length === 0) return { rule: 'empty', index: null };
	if (segments.length > MAX_SEGMENTS) return { rule: 'over-max', index: null };

	for (const [index, { startedAt, endedAt }] of segments.entries()) {
		const start = Date.parse(startedAt);
		const end = Date.parse(endedAt);
		// `Date.parse` yields NaN for anything it can't read, and every comparison against NaN is
		// false — so an unparseable value would slip *through* the ordering checks rather than fail
		// them, and reach the server as a segment nobody validated. Blank strings are NaN too, which
		// is why this one check covers both the half-typed row and the malformed one. Defensive
		// while a `datetime-local` input is the only writer; load-bearing the moment one isn't.
		if (!Number.isFinite(start) || !Number.isFinite(end)) return { rule: 'incomplete', index };
		if (end < start) return { rule: 'ends-before-start', index };
	}

	for (const [index, segment] of segments.entries()) {
		const previous = segments[index - 1];
		if (!previous) continue;
		// Out-of-order rows are rejected rather than sorted, matching the service: a mistyped hour
		// should fail visibly instead of being quietly rearranged.
		if (Date.parse(segment.startedAt) < Date.parse(previous.endedAt)) {
			return { rule: 'overlapping', index };
		}
	}

	return null;
}

export interface SegmentSummary {
	totalMinutes: number;
	leftMinutes: number;
	rightMinutes: number;
	/** The window's bounds as `datetime-local` values, or `null` when no row is complete yet. */
	startedAt: string | null;
	endedAt: string | null;
}

/** Totals for the live summary line, computed the way the backend computes them: per side, rounded
 *  once at the end, and summing only the segments — never the gaps between them, which are pauses.
 *
 *  Incomplete rows are skipped rather than throwing, so a half-typed new row leaves the summary
 *  describing the rows that *are* complete instead of blanking it. */
export function summarizeSegments(segments: EditableSegment[]): SegmentSummary {
	const complete = segments.filter((segment) => segment.startedAt && segment.endedAt);
	const first = complete[0];
	const last = complete[complete.length - 1];
	if (!first || !last) {
		return { totalMinutes: 0, leftMinutes: 0, rightMinutes: 0, startedAt: null, endedAt: null };
	}

	const minutesFor = (side: BreastSideName) =>
		Math.round(
			complete
				.filter((segment) => segment.side === side)
				.reduce(
					(total, segment) =>
						total + (Date.parse(segment.endedAt) - Date.parse(segment.startedAt)) / 60_000,
					0
				)
		);

	const leftMinutes = minutesFor('left');
	const rightMinutes = minutesFor('right');
	return {
		totalMinutes: leftMinutes + rightMinutes,
		leftMinutes,
		rightMinutes,
		startedAt: first.startedAt,
		endedAt: last.endedAt
	};
}

/** Converts a fetched session's segments into editor rows.
 *
 *  An unclosed segment is dropped rather than rendered as a row with a blank end: the edit screen
 *  is for completed sessions, and a row the caregiver never opened has no end to correct. In
 *  practice this only filters anything for a malformed row, since an active session is routed to
 *  the live screen before it reaches the editor. */
export function toEditableSegments(segments: BreastSegment[]): EditableSegment[] {
	return segments
		.filter((segment) => segment.endedAt !== null)
		.map((segment) => ({
			side: segment.side,
			startedAt: toDatetimeLocalValue(segment.startedAt),
			endedAt: toDatetimeLocalValue(segment.endedAt as string)
		}));
}

/** Converts editor rows to the wire shape. Only ever called once `validateSegments` has returned
 *  `null`, so every row is known complete. */
export function toRequestSegments(
	segments: EditableSegment[]
): { side: BreastSideName; startedAt: string; endedAt: string }[] {
	return segments.map((segment) => ({
		side: segment.side,
		startedAt: fromDatetimeLocalValue(segment.startedAt),
		endedAt: fromDatetimeLocalValue(segment.endedAt)
	}));
}
