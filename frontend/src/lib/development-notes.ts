/**
 * The week-by-week development catalogue and the rule for deciding which entry a baby is in.
 *
 * Sibling of `leap-schedule.ts` and deliberately built the same way: pure, framework-free, integer
 * days from the same origin, so every band boundary can be pinned in the fast `unit` project. The
 * two differ in what they describe — leaps are ten sparse windows about behaviour, these are 52
 * dense anchors about capability — and in what the server knows: it stores leap *marks*, and knows
 * nothing at all about these notes.
 *
 * User-facing copy is deliberately absent: names and bodies are dictionary keys (see
 * `locales/en.ts`), and this module only ever deals in numbers and dates.
 */

import { addDays, daysBetween } from '#lib/leap-schedule.js';

/** Which unit an entry is labelled in. Weeks stop being useful once change slows to monthly. */
export type NoteUnit = 'week' | 'month';

/** One entry's fixed position in the catalogue. */
export interface DevelopmentNote {
	/** Dictionary key under `development.notes` — `week9`, `month18`. */
	key: string;
	unit: NoteUnit;
	/** The number shown beside the unit: week 9, month 18. */
	value: number;
	/** First day the entry is current, in whole days from the leap origin. */
	fromDay: number;
}

/** Where an entry stands for a baby on a given day. There is nothing to mark, so age decides. */
export type NoteStatus = 'past' | 'current' | 'upcoming';

/** One entry resolved against a particular baby on a particular day. */
export interface NoteState {
	note: DevelopmentNote;
	status: NoteStatus;
	/** `YYYY-MM-DD` the entry becomes current. */
	startsOn: string;
}

/**
 * How long the final entry stays current.
 *
 * Every other entry is ended by its successor; month 24 has none. Retiring it after a month rather
 * than letting it run forever is what stops a three-year-old's caregiver being shown a note about a
 * two-year-old — past this, the block simply disappears.
 */
export const LAST_NOTE_DURATION_DAYS = 30;

/**
 * The one-line budget for an entry name, in characters.
 *
 * A proxy for rendered width, not a measurement of it: at 320px the Today block has roughly this
 * much room after the `VECKA 9 ·` kicker before the name ellipsizes. Enforced as a test over both
 * dictionaries, since the longer of an en/sv pair is the one that has to fit.
 */
export const MAX_NOTE_NAME_LENGTH = 24;

/** Mean days per month. Only ever used to place the monthly anchors — see `DEVELOPMENT_NOTES`. */
const DAYS_PER_MONTH = 30.44;

/** Ascending `from`…`to` inclusive. Small enough not to be worth a dependency. */
function series(from: number, to: number, step: number): number[] {
	const values: number[] = [];
	for (let value = from; value <= to; value += step) {
		values.push(value);
	}
	return values;
}

function weekNote(value: number): DevelopmentNote {
	return { key: `week${value}`, unit: 'week', value, fromDay: value * 7 };
}

function monthNote(value: number): DevelopmentNote {
	return {
		key: `month${value}`,
		unit: 'month',
		value,
		fromDay: Math.round(value * DAYS_PER_MONTH)
	};
}

/**
 * The catalogue: 52 anchors in whole days from the leap origin, tapering as change slows.
 *
 * Generated from the three band rules rather than written out, because here the bands *are* the
 * content decision — unlike `LEAP_WINDOWS`, where each window came from a source and had to be
 * verified one at a time. Weekly through the half-year when a fortnight is visibly different,
 * fortnightly to the first birthday, monthly to two years.
 *
 * Monthly anchors are `round(month × 30.44)`, not calendar months. `formatBabyAge` counts calendar
 * months and is right to; this catalogue does not, because a uniform integer-day model is what makes
 * every boundary testable, and the two disagree by at most three days by month 24 — well inside the
 * softness the copy carries ("runt den här tiden", never "in week 8"). The consequence is that an
 * entry's label must come from `unit`/`value` here and never from `formatBabyAge`, or the block can
 * read "Månad 14" beside a header saying "13 månader".
 */
export const DEVELOPMENT_NOTES: readonly DevelopmentNote[] = [
	...series(0, 26, 1).map(weekNote),
	...series(28, 50, 2).map(weekNote),
	...series(12, 24, 1).map(monthNote)
];

/** Day after which no entry is current at all — the last anchor plus its month. */
const CATALOGUE_END_DAY =
	Math.max(...DEVELOPMENT_NOTES.map((note) => note.fromDay)) + LAST_NOTE_DURATION_DAYS;

/**
 * Index of the entry current at `ageDays`, or a sentinel outside the array.
 *
 * `-1` means nothing has started (a baby born ahead of its due date) and `length` means everything
 * is behind. Both are deliberately out of range so the comparisons in `buildNoteStates` resolve
 * without a special case: below `-1` nothing is past, above `length` nothing is upcoming.
 */
function currentIndexFor(ageDays: number): number {
	if (ageDays < 0) return -1;
	if (ageDays >= CATALOGUE_END_DAY) return DEVELOPMENT_NOTES.length;

	// Walks forward while the *next* anchor has also been reached. Running off the end yields
	// `undefined`, and `Infinity` stops the walk without a separate length check.
	let index = 0;
	while (ageDays >= (DEVELOPMENT_NOTES[index + 1]?.fromDay ?? Infinity)) {
		index += 1;
	}
	return index;
}

/**
 * Resolves the whole catalogue for one baby on one day.
 *
 * `origin` and `today` are both `YYYY-MM-DD` Stockholm calendar dates — the caller owns resolving
 * "today" (via `appDateString`) and the origin (via `leapOrigin`), so a device in another timezone
 * cannot shift an entry by a day, and a due date is honoured without this module knowing what one
 * is.
 */
export function buildNoteStates(origin: string, today: string): NoteState[] {
	const ageDays = daysBetween(origin, today);
	const current = currentIndexFor(ageDays);

	return DEVELOPMENT_NOTES.map((note, index) => ({
		note,
		status: index === current ? 'current' : index < current ? 'past' : 'upcoming',
		startsOn: addDays(origin, note.fromDay)
	}));
}

/** The single entry the Today block shows, or null before the first anchor and after the last. */
export function currentNote(states: readonly NoteState[]): NoteState | null {
	return states.find((state) => state.status === 'current') ?? null;
}
