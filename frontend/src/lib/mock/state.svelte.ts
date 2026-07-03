// Local mock state for household/baby/timeline data — the backend doesn't have these endpoints
// yet (auth only, see docs/foundation-roadmap.md). Shaped to match what the real API will
// eventually return so swapping this module for real fetch calls is a contained change.
// Persisted to localStorage purely so a page refresh during dev doesn't lose progress.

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
}

export type EventType = 'sleep' | 'bottle' | 'diaper' | 'breastfeed';

export interface TimelineEvent {
	id: string;
	type: EventType;
	at: string; // ISO timestamp
	description: string;
	loggedByInitial: string;
}

interface TodaySnapshot {
	awakeSince: string | null;
	lastSleep: { durationMinutes: number; endedAt: string } | null;
	lastFeed: { summary: string; at: string } | null;
	lastDiaper: { summary: string; at: string } | null;
	suggestedBreastSide: 'L' | 'R';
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
		lastSleep: null,
		lastFeed: null,
		lastDiaper: null,
		suggestedBreastSide: 'R',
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
	mock.household = {
		id: randomId(),
		inviteCode: randomCode(),
		members: [{ id: randomId(), name: currentUserName, isAdmin: true }]
	};
	persist();
}

/** Mock join: any code is accepted and seeds a household as if a partner already set one up. */
export function joinHousehold(code: string, currentUserName: string): void {
	const babyId = randomId();
	mock.household = {
		id: randomId(),
		inviteCode: code.toUpperCase(),
		members: [
			{ id: randomId(), name: 'Partner', isAdmin: true },
			{ id: randomId(), name: currentUserName, isAdmin: false }
		]
	};
	mock.babies = [{ id: babyId, name: 'Elsa', birthDate: '2026-06-14', avatarColor: 'sage' }];
	mock.activeBabyId = babyId;
	mock.today = seedDemoToday();
	persist();
}

/** Seeds a self-consistent "today" snapshot matching the design's example numbers, anchored to now. */
function seedDemoToday(): TodaySnapshot {
	const now = Date.now();
	const minutes = (n: number) => n * 60_000;
	const awakeSince = new Date(now - minutes(84)).toISOString(); // 1h 24m ago

	return {
		awakeSince,
		lastSleep: { durationMinutes: 55, endedAt: awakeSince },
		lastFeed: { summary: 'Breast · L10/R8', at: new Date(now - minutes(42)).toISOString() },
		lastDiaper: { summary: 'Pee', at: new Date(now - minutes(65)).toISOString() },
		suggestedBreastSide: 'R',
		events: [
			{
				id: randomId(),
				type: 'breastfeed',
				at: new Date(now - minutes(42)).toISOString(),
				description: 'Breastfed 18 min · L10/R8',
				loggedByInitial: 'M'
			},
			{
				id: randomId(),
				type: 'diaper',
				at: new Date(now - minutes(65)).toISOString(),
				description: 'Diaper · Pee',
				loggedByInitial: 'D'
			},
			{
				id: randomId(),
				type: 'sleep',
				at: awakeSince,
				description: 'Slept 55 min',
				loggedByInitial: 'M'
			},
			{
				id: randomId(),
				type: 'bottle',
				at: new Date(now - minutes(180)).toISOString(),
				description: 'Bottle 90 ml',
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
