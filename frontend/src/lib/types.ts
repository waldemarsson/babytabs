// Shared cross-domain types for event details, the Today timeline, and breastfeed sessions.
// Relocated from the now-retired `#lib/mock/state.svelte` (R11) — verbatim shapes, just moved so
// they have a home independent of any mock/demo state.

import type { BreastSideName } from '#lib/events.js';

export type DiaperType = 'pee' | 'poop' | 'both' | 'empty';
export type DiaperSize = 'small' | 'large';
export type DiaperVariation =
	| { diaperType: Exclude<DiaperType, 'empty'>; size: DiaperSize }
	| { diaperType: 'empty'; size: null };

// Structured event detail — kept as data, not pre-baked English, so display strings can be
// rendered through the active locale's dictionary (see format.ts's formatEventDescription et al).
export type EventDetail =
	| { kind: 'sleep'; durationMinutes: number }
	| { kind: 'bottle'; amountMl: number }
	| { kind: 'breastfeed'; durationMinutes: number; leftMinutes: number; rightMinutes: number }
	| { kind: 'diaper'; diaperType: DiaperType; size: DiaperSize | null }
	| { kind: 'vitaminD'; drops: number };

export type FeedDetail = Extract<EventDetail, { kind: 'bottle' | 'breastfeed' }>;

export interface TimelineEvent {
	id: string;
	at: string; // ISO timestamp
	// ISO end timestamp, or null while the event is still running. Only meaningful for the
	// durational kinds (sleep/breastfeed) — the backend stores `EndTime == StartTime` for the
	// instant kinds, so the timeline's time column decides range-vs-instant by `detail.kind`,
	// never by this field being non-null (see format.ts's formatEventTime).
	endedAt: string | null;
	detail: EventDetail;
	loggedByInitial: string;
	// Minutes of this event inside the day whose list it came from — see `EventResponse.dayMinutes`.
	// The day's totals sum this — falling back to `detail.durationMinutes` only when this is null —
	// so a sleep crossing midnight counts only its own share on each day. Null for the instant kinds.
	dayMinutes: number | null;
}

export interface ActiveBreastfeed {
	currentSide: BreastSideName;
	currentSideStartedAt: string | null;
	isPaused: boolean;
}
