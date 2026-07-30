import { describe, expect, it } from 'vitest';
import { diaperTypeToBooleans } from '$lib/diapers';

// mvp.md §10.2's mapping table: the UI's four-tile pick against the two booleans the backend
// stores. "nothing" is the one that has to be distinguishable from "not logged" upstream.
describe('diaperTypeToBooleans', () => {
	it.each([
		['pee', { pee: true, poop: false }],
		['poop', { pee: false, poop: true }],
		['both', { pee: true, poop: true }],
		['nothing', { pee: false, poop: false }]
	] as const)('maps %s', (type, expected) => {
		expect(diaperTypeToBooleans(type)).toEqual(expected);
	});
});
