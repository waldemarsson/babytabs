import { beforeEach, describe, expect, it } from 'vitest';
import {
	stashStartedSession,
	takeStartedSession,
	type BreastSessionResponse
} from '#lib/breastfeed.js';

function session(overrides: Partial<BreastSessionResponse> = {}): BreastSessionResponse {
	return {
		eventId: 'f1',
		isActive: true,
		leftMinutes: 0,
		rightMinutes: 0,
		currentSide: 'left',
		currentSideStartedAt: '2026-07-30T12:05:00Z',
		isPaused: false,
		...overrides
	};
}

// The stash is module state, so drain it first or a leftover from one test satisfies the next.
beforeEach(() => {
	takeStartedSession();
});

describe('started-session hand-off', () => {
	it('hands a session from the Feed screen to the breastfeed screen', () => {
		stashStartedSession(session({ eventId: 'f9' }));

		expect(takeStartedSession()).toMatchObject({ eventId: 'f9', currentSide: 'left' });
	});

	it('reports nothing when no session was stashed', () => {
		expect(takeStartedSession()).toBeNull();
	});

	// Cleared on read, so a reload or a later visit falls back to the server rather than replaying
	// a session that has since been finished elsewhere.
	it('clears on read, so a stale session is never replayed', () => {
		stashStartedSession(session());

		expect(takeStartedSession()).not.toBeNull();
		expect(takeStartedSession()).toBeNull();
	});

	it('keeps only the newest stashed session', () => {
		stashStartedSession(session({ eventId: 'f1' }));
		stashStartedSession(session({ eventId: 'f2' }));

		expect(takeStartedSession()).toMatchObject({ eventId: 'f2' });
	});
});
