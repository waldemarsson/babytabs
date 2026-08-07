import { describe, expect, it } from 'vitest';
import { handleError } from './hooks.client';

// `handleError`'s signature is wider than anything this hook reads; the extra fields are
// SvelteKit's and never influence the mapping.
function handle(error: unknown) {
	return handleError({
		error,
		event: {} as never,
		status: 500,
		message: 'Internal Error'
	});
}

describe('handleError', () => {
	// The reason this hook exists at all: without it SvelteKit hands `+error.svelte` the literal
	// string "Internal Error" in a production build and the real message is only console-logged,
	// so neither the user nor a later diagnosis can tell a dead VPN from a genuine bug.
	it('preserves the real message that a production build would otherwise discard', () => {
		expect(handle(new Error('Cannot read properties of null'))?.message).toBe(
			'Cannot read properties of null'
		);
	});

	it('marks a transport-level failure as unreachable', () => {
		const result = handle(new TypeError('Failed to fetch dynamically imported module: /x.js'));

		expect(result?.kind).toBe('unreachable');
	});

	it('marks an ordinary application error as generic', () => {
		expect(handle(new Error('Baby not found'))?.kind).toBe('generic');
	});

	it('treats an HTTP failure as generic, since the server answered', () => {
		expect(handle(new Error('Request failed (500).'))?.kind).toBe('generic');
	});

	it('falls back to a readable message for a thrown string', () => {
		expect(handle('something broke')?.message).toBe('something broke');
	});

	// Empty, not a stand-in string: display copy is the dictionary's job, and `ErrorScreen`
	// substitutes `errorPage.generic.unknownError` when it sees this.
	it.each([
		['null', null],
		['undefined', undefined],
		['a plain object', { code: 17 }],
		['an Error with no message', new Error('')]
	])('returns an empty message for %s rather than leaking its shape', (_label, value) => {
		expect(handle(value)?.message).toBe('');
	});

	// This hook runs *because* something already failed. If it throws, SvelteKit falls back to the
	// bare page this whole trail exists to replace.
	it('never throws, whatever it is handed', () => {
		const hostile = {
			get message() {
				throw new Error('nope');
			}
		};

		expect(() => handle(hostile)).not.toThrow();
	});
});
