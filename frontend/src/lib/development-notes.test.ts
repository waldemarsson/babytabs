import { describe, expect, it } from 'vitest';
import {
	buildNoteStates,
	currentNote,
	DEVELOPMENT_NOTES,
	LAST_NOTE_DURATION_DAYS,
	MAX_NOTE_NAME_LENGTH
} from '#lib/development-notes.js';
import { en } from '#lib/i18n/locales/en.js';
import { sv } from '#lib/i18n/locales/sv.js';

const ORIGIN = '2026-01-01';

/** The Stockholm calendar date `days` after the origin — how these tests express a baby's age. */
function dayAfterOrigin(days: number, origin: string = ORIGIN): string {
	const at = new Date(`${origin}T00:00:00Z`);
	at.setUTCDate(at.getUTCDate() + days);
	return at.toISOString().slice(0, 10);
}

/** The entry current at a given age, by key — null once the catalogue has nothing to say. */
function keyOnDay(day: number): string | null {
	return currentNote(buildNoteStates(ORIGIN, dayAfterOrigin(day)))?.note.key ?? null;
}

const LAST_NOTE = DEVELOPMENT_NOTES.at(-1)!;

describe('the catalogue', () => {
	it('has 52 entries', () => {
		expect(DEVELOPMENT_NOTES).toHaveLength(52);
	});

	it('runs weekly through week 26, fortnightly to week 50, then monthly to month 24', () => {
		const weekly = DEVELOPMENT_NOTES.filter((note) => note.unit === 'week');
		const monthly = DEVELOPMENT_NOTES.filter((note) => note.unit === 'month');

		expect(weekly.map((note) => note.value)).toEqual([
			...Array.from({ length: 27 }, (_, index) => index),
			28,
			30,
			32,
			34,
			36,
			38,
			40,
			42,
			44,
			46,
			48,
			50
		]);
		expect(monthly.map((note) => note.value)).toEqual([
			12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24
		]);
	});

	it('places weekly anchors seven days apart and monthly ones on the mean month', () => {
		expect(DEVELOPMENT_NOTES[0]!.fromDay).toBe(0);
		expect(DEVELOPMENT_NOTES[26]!.fromDay).toBe(182);
		expect(DEVELOPMENT_NOTES[27]!.fromDay).toBe(196);
		expect(DEVELOPMENT_NOTES[38]!.fromDay).toBe(350);
		expect(DEVELOPMENT_NOTES[39]!.fromDay).toBe(365);
		expect(LAST_NOTE.fromDay).toBe(731);
	});

	it('never repeats or reverses a day, so exactly one entry can be current', () => {
		const days = DEVELOPMENT_NOTES.map((note) => note.fromDay);
		expect(days).toEqual([...days].sort((a, b) => a - b));
		expect(new Set(days).size).toBe(days.length);
	});

	it('keys every entry by its own unit and value', () => {
		expect(DEVELOPMENT_NOTES[9]!.key).toBe('week9');
		expect(DEVELOPMENT_NOTES.at(-1)!.key).toBe('month24');
		expect(new Set(DEVELOPMENT_NOTES.map((note) => note.key)).size).toBe(52);
	});
});

describe('which entry is current', () => {
	it('turns over on the day an anchor is reached, not the day before', () => {
		expect(keyOnDay(62)).toBe('week8');
		expect(keyOnDay(63)).toBe('week9');
	});

	it('starts at week 0 on the day the origin is reached', () => {
		expect(keyOnDay(0)).toBe('week0');
	});

	it('crosses the weekly-to-fortnightly seam at day 196', () => {
		expect(keyOnDay(195)).toBe('week26');
		expect(keyOnDay(196)).toBe('week28');
	});

	it('crosses the fortnightly-to-monthly seam at day 365', () => {
		expect(keyOnDay(364)).toBe('week50');
		expect(keyOnDay(365)).toBe('month12');
	});

	it('keeps the last entry for a month, then retires the catalogue', () => {
		// Nothing succeeds month 24, so `LAST_NOTE_DURATION_DAYS` is what ends it — day 760 is the
		// last day anything is current, and from 761 the Today block disappears entirely.
		expect(keyOnDay(LAST_NOTE.fromDay)).toBe('month24');
		expect(keyOnDay(LAST_NOTE.fromDay + LAST_NOTE_DURATION_DAYS - 1)).toBe('month24');
		expect(keyOnDay(LAST_NOTE.fromDay + LAST_NOTE_DURATION_DAYS)).toBeNull();
		expect(keyOnDay(760)).toBe('month24');
		expect(keyOnDay(761)).toBeNull();
	});

	it('has nothing current for a baby born ahead of its due date', () => {
		expect(keyOnDay(-1)).toBeNull();
		expect(keyOnDay(-30)).toBeNull();
	});
});

describe('the statuses around the current entry', () => {
	it('marks everything earlier past and everything later upcoming', () => {
		const states = buildNoteStates(ORIGIN, dayAfterOrigin(63));
		const statuses = states.map((state) => state.status);

		expect(statuses.slice(0, 9)).toEqual(Array(9).fill('past'));
		expect(statuses[9]).toBe('current');
		expect(statuses.slice(10)).toEqual(Array(42).fill('upcoming'));
	});

	it('calls every entry upcoming before the origin', () => {
		const states = buildNoteStates(ORIGIN, dayAfterOrigin(-1));
		expect(states.every((state) => state.status === 'upcoming')).toBe(true);
	});

	it('calls every entry past once the catalogue has retired', () => {
		const states = buildNoteStates(ORIGIN, dayAfterOrigin(761));
		expect(states.every((state) => state.status === 'past')).toBe(true);
	});
});

describe('the origin', () => {
	it('shifts the whole catalogue, so a due date four weeks later moves every entry four weeks', () => {
		// The module never sees a due date — `leapOrigin` has already resolved one into this string.
		// That is the whole of AC4: a later origin is a later timeline, with nothing else to it.
		const later = '2026-01-29';
		const onBirthDate = buildNoteStates(ORIGIN, dayAfterOrigin(63));
		const onDueDate = buildNoteStates(later, dayAfterOrigin(63));

		expect(currentNote(onBirthDate)?.note.key).toBe('week9');
		expect(currentNote(onDueDate)?.note.key).toBe('week5');
		expect(onDueDate[9]!.startsOn).toBe(dayAfterOrigin(DEVELOPMENT_NOTES[9]!.fromDay, later));
	});

	it('reports the calendar date each entry opens on', () => {
		const states = buildNoteStates(ORIGIN, dayAfterOrigin(0));
		expect(states[0]!.startsOn).toBe('2026-01-01');
		expect(states[9]!.startsOn).toBe('2026-03-05');
	});
});

describe('the copy behind the catalogue', () => {
	// Written here rather than in an i18n test because these are assertions about the *catalogue* —
	// that every anchor has words, and that those words fit the one line the Today block gives them.
	// `npm run check` already enforces that `sv` matches `en` structurally; this covers what the type
	// system cannot see.
	const locales = { en, sv };

	it('has a name and a body for every entry, in both locales', () => {
		for (const [locale, dictionary] of Object.entries(locales)) {
			for (const note of DEVELOPMENT_NOTES) {
				const entry =
					dictionary.development.notes[note.key as keyof typeof dictionary.development.notes];
				expect(entry, `${locale} is missing ${note.key}`).toBeDefined();
				expect(entry.name.length, `${locale} ${note.key} name`).toBeGreaterThan(0);
				expect(entry.body.length, `${locale} ${note.key} body`).toBeGreaterThan(0);
			}
		}
	});

	it('carries no note key the catalogue does not have', () => {
		const keys = new Set(DEVELOPMENT_NOTES.map((note) => note.key));
		for (const [locale, dictionary] of Object.entries(locales)) {
			for (const key of Object.keys(dictionary.development.notes)) {
				expect(keys.has(key), `${locale} has an orphan note ${key}`).toBe(true);
			}
		}
	});

	it('keeps every name inside the one-line budget, in both locales', () => {
		// The Today block is a single row: a name over budget ellipsizes and the caregiver reads half
		// a headline. The longer of an en/sv pair is the one that has to fit, so both are asserted.
		for (const [locale, dictionary] of Object.entries(locales)) {
			for (const note of DEVELOPMENT_NOTES) {
				const { name } =
					dictionary.development.notes[note.key as keyof typeof dictionary.development.notes];
				expect(name.length, `${locale} ${note.key}: "${name}"`).toBeLessThanOrEqual(
					MAX_NOTE_NAME_LENGTH
				);
			}
		}
	});

	it('credits the two Swedish sources, and says which part is ours', () => {
		for (const dictionary of Object.values(locales)) {
			expect(dictionary.development.overview.sourceNote).toContain('Rikshandboken');
			expect(dictionary.development.overview.sourceNote).toContain('1177');
			expect(dictionary.development.overview.sourceOwnWords.length).toBeGreaterThan(0);
		}
	});
});
