import { describe, expect, it } from 'vitest';
import { diaperVariationToRequest } from '#lib/diapers.js';

describe('diaperVariationToRequest', () => {
	it.each([
		[
			{ diaperType: 'pee', size: 'small' },
			{ pee: true, poop: false, size: 'small' }
		],
		[
			{ diaperType: 'pee', size: 'large' },
			{ pee: true, poop: false, size: 'large' }
		],
		[
			{ diaperType: 'poop', size: 'small' },
			{ pee: false, poop: true, size: 'small' }
		],
		[
			{ diaperType: 'poop', size: 'large' },
			{ pee: false, poop: true, size: 'large' }
		],
		[
			{ diaperType: 'both', size: 'small' },
			{ pee: true, poop: true, size: 'small' }
		],
		[
			{ diaperType: 'both', size: 'large' },
			{ pee: true, poop: true, size: 'large' }
		],
		[
			{ diaperType: 'empty', size: null },
			{ pee: false, poop: false, size: null }
		]
	] as const)('maps %#', (variation, expected) => {
		expect(diaperVariationToRequest(variation)).toEqual(expected);
	});
});
