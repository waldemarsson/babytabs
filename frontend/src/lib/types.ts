// Shared cross-domain types for event details, the Today timeline, and breastfeed sessions.
// Relocated from the now-retired `$lib/mock/state.svelte` (R11) — verbatim shapes, just moved so
// they have a home independent of any mock/demo state.

export type DiaperType = 'pee' | 'poop' | 'both' | 'nothing';

// Structured event detail — kept as data, not pre-baked English, so display strings can be
// rendered through the active locale's dictionary (see format.ts's formatEventDescription et al).
export type EventDetail =
	| { kind: 'sleep'; durationMinutes: number }
	| { kind: 'bottle'; amountMl: number }
	| { kind: 'breastfeed'; durationMinutes: number; leftMinutes: number; rightMinutes: number }
	| { kind: 'diaper'; diaperType: DiaperType };

export type FeedDetail = Extract<EventDetail, { kind: 'bottle' | 'breastfeed' }>;

export interface TimelineEvent {
	id: string;
	at: string; // ISO timestamp
	detail: EventDetail;
	loggedByInitial: string;
}

export type BreastSide = 'L' | 'R';

export interface BreastfeedSegment {
	side: BreastSide;
	startedAt: string;
	endedAt: string | null;
}

export interface ActiveBreastfeed {
	segments: BreastfeedSegment[];
}
