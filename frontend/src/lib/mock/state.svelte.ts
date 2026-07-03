// Local mock state for household/baby/timeline data — the backend doesn't have these endpoints
// yet (auth only, see docs/foundation-roadmap.md). Shaped to match what the real API will
// eventually return so swapping this module for real fetch calls is a contained change.
// Persisted to localStorage purely so a page refresh during dev doesn't lose progress.

import { SvelteDate } from 'svelte/reactivity';
import type {
	EventDetailResponse,
	EventResponse,
	FeedSummary as ServerFeedSummary,
	TodayResponse
} from '$lib/events';

export type AvatarColor = 'sage' | 'peach' | 'blue' | 'lavender';

export interface Baby {
	id: string;
	name: string;
	birthDate: string; // YYYY-MM-DD
	avatarColor: AvatarColor;
}

export interface HouseholdMember {
	id: string;
	name: string;
	isAdmin: boolean;
}

export interface Household {
	id: string;
	inviteCode: string;
	members: HouseholdMember[];
	currentUserId: string;
}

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

export interface DiaperCounts {
	total: number;
	pee: number;
	poop: number;
	nothing: number;
}

interface TodaySnapshot {
	awakeSince: string | null;
	sleepingSince: string | null;
	activeBreastfeed: ActiveBreastfeed | null;
	lastSleep: { durationMinutes: number; endedAt: string } | null;
	lastFeed: { detail: FeedDetail; at: string } | null;
	lastDiaper: { diaperType: DiaperType; at: string } | null;
	suggestedBreastSide: BreastSide;
	diaperCounts: DiaperCounts;
	events: TimelineEvent[];
}

interface MockData {
	household: Household | null;
	babies: Baby[];
	activeBabyId: string | null;
	today: TodaySnapshot;
}

const STORAGE_KEY = 'babytabs-mock-v1';

function emptyToday(): TodaySnapshot {
	return {
		awakeSince: null,
		sleepingSince: null,
		activeBreastfeed: null,
		lastSleep: null,
		lastFeed: null,
		lastDiaper: null,
		suggestedBreastSide: 'R',
		diaperCounts: { total: 0, pee: 0, poop: 0, nothing: 0 },
		events: []
	};
}

function loadInitial(): MockData {
	if (typeof localStorage !== 'undefined') {
		const raw = localStorage.getItem(STORAGE_KEY);
		if (raw) {
			try {
				return JSON.parse(raw) as MockData;
			} catch {
				// corrupt/old shape — fall through to defaults
			}
		}
	}
	return { household: null, babies: [], activeBabyId: null, today: emptyToday() };
}

export const mock = $state<MockData>(loadInitial());

function persist() {
	if (typeof localStorage !== 'undefined') {
		localStorage.setItem(STORAGE_KEY, JSON.stringify(mock));
	}
}

function randomCode(): string {
	const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O/1/I — matches invite-code legibility intent
	const segment = () =>
		Array.from({ length: 4 }, () => chars[Math.floor(Math.random() * chars.length)]).join('');
	return `${segment()}-${segment()}`;
}

function randomId(): string {
	return crypto.randomUUID();
}

export function hasCompletedOnboarding(): boolean {
	return mock.household !== null && mock.babies.length > 0;
}

export function getActiveBaby(): Baby | null {
	return mock.babies.find((b) => b.id === mock.activeBabyId) ?? null;
}

export function createHousehold(currentUserName: string): void {
	const currentUserId = randomId();
	mock.household = {
		id: randomId(),
		inviteCode: randomCode(),
		members: [{ id: currentUserId, name: currentUserName, isAdmin: true }],
		currentUserId
	};
	persist();
}

/** Mock join: any code is accepted and seeds a household as if a partner already set one up. */
export function joinHousehold(code: string, currentUserName: string): void {
	const babyId = randomId();
	const currentUserId = randomId();
	mock.household = {
		id: randomId(),
		inviteCode: code.toUpperCase(),
		members: [
			{ id: randomId(), name: 'Partner', isAdmin: true },
			{ id: currentUserId, name: currentUserName, isAdmin: false }
		],
		currentUserId
	};
	mock.babies = [{ id: babyId, name: 'Elsa', birthDate: '2026-06-14', avatarColor: 'sage' }];
	mock.activeBabyId = babyId;
	mock.today = seedDemoToday();
	persist();
}

/** Initial of the signed-in user, for attributing newly-logged events; '?' if unavailable. */
export function getCurrentUserInitial(): string {
	const household = mock.household;
	if (!household) return '?';
	const member = household.members.find((m) => m.id === household.currentUserId);
	return member?.name[0]?.toUpperCase() ?? '?';
}

/** Seeds a self-consistent "today" snapshot matching the design's example numbers, anchored to now. */
function seedDemoToday(): TodaySnapshot {
	const now = Date.now();
	const minutes = (n: number) => n * 60_000;
	const awakeSince = new Date(now - minutes(84)).toISOString(); // 1h 24m ago

	return {
		awakeSince,
		sleepingSince: null,
		activeBreastfeed: null,
		lastSleep: { durationMinutes: 55, endedAt: awakeSince },
		lastFeed: {
			detail: { kind: 'breastfeed', durationMinutes: 18, leftMinutes: 10, rightMinutes: 8 },
			at: new Date(now - minutes(42)).toISOString()
		},
		lastDiaper: { diaperType: 'pee', at: new Date(now - minutes(65)).toISOString() },
		suggestedBreastSide: 'R',
		diaperCounts: { total: 1, pee: 1, poop: 0, nothing: 0 },
		events: [
			{
				id: randomId(),
				detail: { kind: 'breastfeed', durationMinutes: 18, leftMinutes: 10, rightMinutes: 8 },
				at: new Date(now - minutes(42)).toISOString(),
				loggedByInitial: 'M'
			},
			{
				id: randomId(),
				detail: { kind: 'diaper', diaperType: 'pee' },
				at: new Date(now - minutes(65)).toISOString(),
				loggedByInitial: 'D'
			},
			{
				id: randomId(),
				detail: { kind: 'sleep', durationMinutes: 55 },
				at: awakeSince,
				loggedByInitial: 'M'
			},
			{
				id: randomId(),
				detail: { kind: 'bottle', amountMl: 90 },
				at: new Date(now - minutes(180)).toISOString(),
				loggedByInitial: 'D'
			}
		]
	};
}

export function addBaby(name: string, birthDate: string, avatarColor: AvatarColor): void {
	const baby: Baby = { id: randomId(), name, birthDate, avatarColor };
	mock.babies = [...mock.babies, baby];
	mock.activeBabyId = baby.id;
	mock.today = seedDemoToday();
	persist();
}

function addEvent(detail: EventDetail, at: string): void {
	mock.today.events = [
		{ id: randomId(), at, detail, loggedByInitial: getCurrentUserInitial() },
		...mock.today.events
	];
}

/** Rebuilds the lastSleep/lastFeed/lastDiaper snapshot fields from the events list — used after an
 *  undo removes the most recent event, so the "last X" cards fall back to the next most recent. */
function recomputeLastSnapshotsFromEvents(): void {
	const sleepEvent = mock.today.events.find(
		(e): e is TimelineEvent & { detail: Extract<EventDetail, { kind: 'sleep' }> } =>
			e.detail.kind === 'sleep'
	);
	const feedEvent = mock.today.events.find(
		(e): e is TimelineEvent & { detail: FeedDetail } =>
			e.detail.kind === 'bottle' || e.detail.kind === 'breastfeed'
	);
	const diaperEvent = mock.today.events.find(
		(e): e is TimelineEvent & { detail: Extract<EventDetail, { kind: 'diaper' }> } =>
			e.detail.kind === 'diaper'
	);

	mock.today.lastSleep = sleepEvent
		? { durationMinutes: sleepEvent.detail.durationMinutes, endedAt: sleepEvent.at }
		: null;
	mock.today.lastFeed = feedEvent ? { detail: feedEvent.detail, at: feedEvent.at } : null;
	mock.today.lastDiaper = diaperEvent
		? { diaperType: diaperEvent.detail.diaperType, at: diaperEvent.at }
		: null;
}

/** Removes the most recently logged event and rebuilds the "last X" cards from what remains.
 *  Only offered from the Diaper/Bottle saved screens — undoing a stopped timer (Sleep/Breastfeed)
 *  would also need to restore the session it ended, which isn't a plain-data revert; those flows
 *  offer an "Edit" affordance instead once the timeline/edit-event screen exists. */
export function undoLastEvent(): void {
	const [, ...rest] = mock.today.events;
	mock.today.events = rest;
	recomputeLastSnapshotsFromEvents();
	persist();
}

export function logDiaper(diaperType: DiaperType): void {
	const at = new SvelteDate().toISOString();
	mock.today.lastDiaper = { diaperType, at };
	addEvent({ kind: 'diaper', diaperType }, at);
	persist();
}

export function logBottle(amountMl: number): void {
	const at = new SvelteDate().toISOString();
	const detail: EventDetail = { kind: 'bottle', amountMl };
	mock.today.lastFeed = { detail, at };
	addEvent(detail, at);
	persist();
}

export function startSleep(): void {
	mock.today.sleepingSince = new SvelteDate().toISOString();
	mock.today.awakeSince = null;
	persist();
}

export interface StopSleepResult {
	durationMinutes: number;
	startedAt: string;
	endedAt: string;
}

export function stopSleep(): StopSleepResult {
	const startedAt = mock.today.sleepingSince;
	if (!startedAt) throw new Error('No active sleep session.');

	const endedAt = new SvelteDate().toISOString();
	const durationMinutes = Math.max(
		1,
		Math.round((new SvelteDate(endedAt).getTime() - new SvelteDate(startedAt).getTime()) / 60_000)
	);

	mock.today.lastSleep = { durationMinutes, endedAt };
	mock.today.sleepingSince = null;
	mock.today.awakeSince = endedAt;
	addEvent({ kind: 'sleep', durationMinutes }, endedAt);
	persist();

	return { durationMinutes, startedAt, endedAt };
}

export function startBreastfeed(side: BreastSide): void {
	const now = new SvelteDate().toISOString();
	mock.today.activeBreastfeed = { segments: [{ side, startedAt: now, endedAt: null }] };
	persist();
}

export function switchBreastfeedSide(): void {
	const active = mock.today.activeBreastfeed;
	const current = active?.segments[active.segments.length - 1];
	if (!active || !current) return;

	const now = new SvelteDate().toISOString();
	current.endedAt = now;
	const nextSide: BreastSide = current.side === 'L' ? 'R' : 'L';
	active.segments = [...active.segments, { side: nextSide, startedAt: now, endedAt: null }];
	persist();
}

function segmentMinutes(segment: BreastfeedSegment, nowMs: number): number {
	const endMs = segment.endedAt ? new Date(segment.endedAt).getTime() : nowMs;
	return (endMs - new Date(segment.startedAt).getTime()) / 60_000;
}

export interface FinishBreastfeedResult {
	durationMinutes: number;
	leftMinutes: number;
	rightMinutes: number;
}

export function finishBreastfeed(): FinishBreastfeedResult {
	const active = mock.today.activeBreastfeed;
	if (!active) throw new Error('No active breastfeed session.');

	const nowMs = Date.now();
	const last = active.segments[active.segments.length - 1];
	if (last && !last.endedAt) last.endedAt = new SvelteDate(nowMs).toISOString();

	const totalFor = (side: BreastSide) =>
		Math.round(
			active.segments
				.filter((s) => s.side === side)
				.reduce((sum, s) => sum + segmentMinutes(s, nowMs), 0)
		);
	const leftMinutes = totalFor('L');
	const rightMinutes = totalFor('R');
	const durationMinutes = leftMinutes + rightMinutes;
	const at = new SvelteDate(nowMs).toISOString();
	const startingSide = active.segments[0]?.side ?? 'L';

	const detail: EventDetail = { kind: 'breastfeed', durationMinutes, leftMinutes, rightMinutes };
	mock.today.lastFeed = { detail, at };
	addEvent(detail, at);

	// Recommend the side with less total time; tie-break to the opposite of the starting side
	// (product doc §8.4).
	mock.today.suggestedBreastSide =
		leftMinutes === rightMinutes
			? startingSide === 'L'
				? 'R'
				: 'L'
			: leftMinutes < rightMinutes
				? 'L'
				: 'R';
	mock.today.activeBreastfeed = null;
	persist();

	return { durationMinutes, leftMinutes, rightMinutes };
}

// --- Server sync (R2+) ---------------------------------------------------------------------
// The Today screen now reads from the real backend (`$lib/events`), while quick actions still
// write to this mock module until R3-R6 replace each one with a real endpoint (see
// docs/backend-roadmap.md). `seedTodayFromServer` is the bridge: it maps the real read-side
// response onto this module's existing `TodaySnapshot` shape so `+page.svelte` keeps rendering
// from a single `mock.today` object rather than merging two sources of truth at render time.

function toFeedDetail(feed: ServerFeedSummary): FeedDetail | null {
	if (feed.kind === 'bottle') {
		return { kind: 'bottle', amountMl: feed.amountMl };
	}
	if (feed.isActive) {
		// An active breastfeed session is rendered through `activeBreastfeed` instead, which
		// stays mock-write-owned until R6 wires the real breastfeed endpoints.
		return null;
	}
	return {
		kind: 'breastfeed',
		durationMinutes: feed.leftMinutes + feed.rightMinutes,
		leftMinutes: feed.leftMinutes,
		rightMinutes: feed.rightMinutes
	};
}

function toEventDetail(detail: EventDetailResponse): EventDetail {
	switch (detail.kind) {
		case 'sleep':
			return { kind: 'sleep', durationMinutes: detail.durationMinutes };
		case 'bottle':
			return { kind: 'bottle', amountMl: detail.amountMl };
		case 'breastfeed':
			return {
				kind: 'breastfeed',
				durationMinutes: detail.durationMinutes,
				leftMinutes: detail.leftMinutes,
				rightMinutes: detail.rightMinutes
			};
		case 'diaper':
			return { kind: 'diaper', diaperType: detail.diaperType };
	}
}

/** Seeds the Today screen's read-only fields (last sleep/feed/diaper, suggested breast side, and
 *  the event timeline) from the real backend. `awakeSince`/`sleepingSince`/`activeBreastfeed` are
 *  deliberately left untouched — no real write endpoint exists for sleep/breastfeed until R5/R6
 *  land, so those stay mock-write-owned until then.
 *
 *  Guards against wiping in-session mock demo progress: since no real writes exist yet during
 *  R2-R5, the server keeps returning empty data even after a mock quick action has been used —
 *  skip seeding when the server has nothing and there's local state that would otherwise be lost.
 *  Once a given write vertical goes real, the server list stops being empty and the "prefer real
 *  data" branch below takes over on its own; this function needs no changes at each R3-R6 step. */
export function seedTodayFromServer(today: TodayResponse, events: EventResponse[]): void {
	if (events.length === 0 && mock.today.events.length > 0) {
		return;
	}

	if (today.lastSleep && !today.lastSleep.isActive) {
		mock.today.lastSleep = {
			durationMinutes: today.lastSleep.durationMinutes ?? 0,
			endedAt: today.lastSleep.endedAt ?? today.lastSleep.startedAt
		};
	} else if (!today.lastSleep) {
		mock.today.lastSleep = null;
	}

	if (today.lastFeed) {
		const detail = toFeedDetail(today.lastFeed);
		if (detail) {
			mock.today.lastFeed = { detail, at: today.lastFeed.at };
		}
	} else {
		mock.today.lastFeed = null;
	}

	mock.today.lastDiaper = today.lastDiaper;
	mock.today.diaperCounts = today.diaperCounts;

	if (today.suggestedNextBreastSide) {
		mock.today.suggestedBreastSide = today.suggestedNextBreastSide === 'left' ? 'L' : 'R';
	}

	mock.today.events = events.map((event) => ({
		id: event.id,
		at: event.startTime,
		detail: toEventDetail(event.detail),
		loggedByInitial: '?'
	}));

	persist();
}
