/**
 * The development-leap catalogue and every rule for deciding where a baby is in it.
 *
 * Pure and framework-free on purpose — no `#lib` imports beyond types, no network, no runes — so
 * each of the ten windows can be pinned at its boundaries in the fast `unit` project, the same way
 * `weight-chart.ts` is. The server stores caregiver *marks* and nothing else; the catalogue lives
 * here as shipped client content, so correcting a window is a release rather than a migration.
 *
 * User-facing copy is deliberately absent: names and descriptions are dictionary keys (see
 * `locales/en.ts`), and this module only ever deals in numbers and dates.
 */

/** What a caregiver can record about a leap. Mirrors the backend's `LeapMark`. */
export type LeapMark = 'inProgress' | 'completed';

/**
 * Where a leap stands for a given baby on a given day. The three derived values come from the
 * baby's age; the two marks are what a caregiver said, and always win.
 *
 * `upcoming` covers *every* not-yet-started leap, however distant — that is what lets the overview
 * screen list all ten for a newborn. Deciding whether one is close enough to surface on Today is
 * `cardLeap`'s job, not the status's.
 */
export type LeapStatus = 'upcoming' | 'ongoing' | 'past' | LeapMark;

/** One leap's fixed position in the catalogue, in whole days from the leap origin. */
export interface LeapWindow {
	/** 1–10, matching the numbering caregivers see. */
	number: number;
	/** First day of the window, inclusive. */
	startDay: number;
	/** Last day of the window, inclusive; null for the two leaps the source leaves open-ended. */
	endDay: number | null;
}

/** One leap resolved against a particular baby on a particular day. */
export interface LeapState {
	number: number;
	status: LeapStatus;
	/** `YYYY-MM-DD` the window opens. */
	startsOn: string;
	/** `YYYY-MM-DD` the window closes, or null when the leap has no defined end. */
	endsOn: string | null;
	/** Negative once the window has opened. Drives the "starts in N days" line. */
	daysUntilStart: number;
}

/**
 * How far ahead of a window opening the Today card appears.
 *
 * Two weeks rather than one: the point of the card is to reframe a hard week as expected *before*
 * it starts, which needs enough runway to be read as a warning rather than an explanation.
 */
export const UPCOMING_LOOKAHEAD_DAYS = 14;

/**
 * The catalogue, in whole days from the leap origin.
 *
 * Days, not fractional weeks, because every other date calculation in this app is integer day
 * arithmetic and "4.6 weeks" has no meaning on a calendar. Each window runs from the earliest onset
 * the source gives to that onset plus the midpoint of the duration it states — see
 * `.trailmix/trail/development-leaps/spec.md` for the derivation and the human verification behind
 * these numbers. They are a product decision: changing one is a deliberate act, not a bug fix.
 *
 * Leaps 9 and 10 have no stated duration ("denna fas håller i lite längre"), so they carry no end.
 * An open-ended leap runs until the next one opens; leap 10, having no successor, never ends by age
 * alone and is closed only by a caregiver marking it.
 */
export const LEAP_WINDOWS: readonly LeapWindow[] = [
	{ number: 1, startDay: 28, endDay: 32 },
	{ number: 2, startDay: 56, endDay: 65 },
	{ number: 3, startDay: 77, endDay: 81 },
	{ number: 4, startDay: 126, endDay: 151 },
	{ number: 5, startDay: 182, endDay: 203 },
	{ number: 6, startDay: 252, endDay: 284 },
	{ number: 7, startDay: 322, endDay: 357 },
	{ number: 8, startDay: 385, endDay: 417 },
	{ number: 9, startDay: 448, endDay: null },
	{ number: 10, startDay: 525, endDay: null }
];

/**
 * Which date the leap timeline is measured from.
 *
 * The due date when there is one, because that is how the framework counts: a baby born five weeks
 * early reaches each leap roughly five weeks after its birth date would suggest. Falling back to
 * the birth date is right for a baby born near term and knowingly wrong for a preterm one — which
 * is exactly why the field is offered, and why the overview says which origin it used.
 */
export function leapOrigin(birthDate: string, dueDate: string | null | undefined): string {
	return dueDate ?? birthDate;
}

/**
 * Whole days from `from` to `to`, both `YYYY-MM-DD`.
 *
 * Parsed at UTC purely to borrow `Date`'s calendar rollover; no instant and no zone is involved, so
 * this is not the `toISOString()` day-shift trap. Both inputs are already Stockholm calendar dates
 * (see `app-timezone.ts`), and the difference between two calendar dates is zone-independent.
 */
export function daysBetween(from: string, to: string): number {
	const start = Date.parse(`${from}T00:00:00Z`);
	const end = Date.parse(`${to}T00:00:00Z`);
	return Math.round((end - start) / 86_400_000);
}

/**
 * The `YYYY-MM-DD` that is `days` after `date`. Same UTC-parse reasoning as `daysBetween`.
 *
 * Exported alongside `daysBetween` because `development-notes.ts` runs the identical arithmetic
 * from the identical origin; a second copy of the UTC-parse reasoning is a second place for it to
 * drift.
 */
export function addDays(date: string, days: number): string {
	const at = new Date(`${date}T00:00:00Z`);
	at.setUTCDate(at.getUTCDate() + days);
	return at.toISOString().slice(0, 10);
}

/**
 * Resolves the whole catalogue for one baby on one day.
 *
 * `origin` and `today` are both `YYYY-MM-DD` Stockholm calendar dates — the caller owns resolving
 * "today" (via `appDateString`), so a device in another timezone cannot shift a window by a day.
 * `marks` holds only the leaps a caregiver has an opinion about; the rest derive from age.
 */
export function buildLeapStates(
	origin: string,
	marks: Partial<Record<number, LeapMark>>,
	today: string
): LeapState[] {
	const ageDays = daysBetween(origin, today);

	return LEAP_WINDOWS.map((window, index) => {
		// An open-ended leap gives way to the next one rather than running forever. Leap 10 has no
		// successor, so it stays ongoing until marked — which is the only honest reading of a source
		// that declines to give it an end.
		const effectiveEnd = window.endDay ?? LEAP_WINDOWS[index + 1]?.startDay ?? null;
		const hasEnded = effectiveEnd !== null && ageDays > effectiveEnd;

		const derived: LeapStatus = hasEnded
			? 'past'
			: ageDays >= window.startDay
				? 'ongoing'
				: 'upcoming';

		return {
			number: window.number,
			// A mark is the status, with no window arithmetic behind it: the caregiver watching the
			// baby is a better source than a table of average ages.
			status: marks[window.number] ?? derived,
			startsOn: addDays(origin, window.startDay),
			endsOn: window.endDay === null ? null : addDays(origin, window.endDay),
			daysUntilStart: window.startDay - ageDays
		};
	});
}

/**
 * The single leap the Today card shows, or null when none qualifies.
 *
 * Ongoing beats upcoming, and the lower number breaks a tie. That tie is reachable: the 14-day
 * lookahead is wider than the gap between leap 2 closing (day 65) and leap 3 opening (day 77), so
 * for two days both qualify at once.
 *
 * `completed` and `past` never surface — a caregiver who has said a leap is behind them should not
 * keep seeing it. `inProgress` counts as ongoing however old the baby is, since it means the
 * caregiver is watching it happen right now.
 */
export function cardLeap(
	states: readonly LeapState[],
	lookaheadDays: number = UPCOMING_LOOKAHEAD_DAYS
): LeapState | null {
	const ongoing = states.find(
		(state) => state.status === 'ongoing' || state.status === 'inProgress'
	);
	if (ongoing) {
		return ongoing;
	}

	return (
		states.find((state) => state.status === 'upcoming' && state.daysUntilStart <= lookaheadDays) ??
		null
	);
}
