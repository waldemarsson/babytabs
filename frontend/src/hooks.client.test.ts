import { describe, expect, it } from 'vitest';
import { handleError } from './hooks.client';

// `handleError`'s signature is wider than anything this hook reads; the extra fields are
// SvelteKit's and never influence the mapping. `kind: 'unknown'` is a value thrown by app code or
// a library it calls — the one kind whose `error` field is the raw thrown value, and the same
// shape this hook saw before the SvelteKit 3 migration.
function handle(error: unknown) {
	const result = handleError({
		kind: 'unknown',
		error,
		event: {} as never
	});
	if (!result || !('message' in result)) {
		throw new Error('expected the unknown-error arm, which always sets a message');
	}
	return result;
}

describe('handleError', () => {
	// The reason this hook exists at all: without it SvelteKit hands `+error.svelte` the literal
	// string "Internal Error" in a production build and the real message is only console-logged,
	// so neither the user nor a later diagnosis can tell a dead VPN from a genuine bug.
	it('preserves the real message that a production build would otherwise discard', () => {
		expect(handle(new Error('Cannot read properties of null')).message).toBe(
			'Cannot read properties of null'
		);
	});

	it('marks a transport-level failure as unreachable', () => {
		const result = handle(new TypeError('Failed to fetch dynamically imported module: /x.js'));

		expect(result.kind).toBe('unreachable');
	});

	it('marks an ordinary application error as generic', () => {
		expect(handle(new Error('Baby not found')).kind).toBe('generic');
	});

	it('treats an HTTP failure as generic, since the server answered', () => {
		expect(handle(new Error('Request failed (500).')).kind).toBe('generic');
	});

	it('falls back to a readable message for a thrown string', () => {
		expect(handle('something broke').message).toBe('something broke');
	});

	// Empty, not a stand-in string: display copy is the dictionary's job, and `ErrorScreen`
	// substitutes `errorPage.generic.unknownError` when it sees this.
	it.each([
		['null', null],
		['undefined', undefined],
		['a plain object', { code: 17 }],
		['an Error with no message', new Error('')]
	])('returns an empty message for %s rather than leaking its shape', (_label, value) => {
		expect(handle(value).message).toBe('');
	});

	// SvelteKit 3 routes app errors (the `error()` helper) and framework errors (a 404) through
	// this hook too; SvelteKit 2 did not. Both already carry a safe message, so the hook must
	// leave `message` alone — returning its own would overwrite a 404's "Not Found" with `''`,
	// which is exactly the regression these cases exist to pin down.
	describe('errors that arrive with a message of their own', () => {
		it.each([
			['framework', { status: 404, message: 'Not Found' }],
			['app', { message: 'Baby not found', kind: 'generic' as const }]
		])('leaves a %s error’s own message to be inherited', (kind, error) => {
			const result = handleError({
				kind,
				error,
				event: {} as never
			} as Parameters<typeof handleError>[0]);

			expect(result).not.toBeUndefined();
			expect('message' in result!).toBe(false);
		});

		it('still classifies them as generic, so the error page can probe from there', () => {
			const result = handleError({
				kind: 'framework',
				error: { status: 404, message: 'Not Found' },
				event: {} as never
			});

			expect(result!.kind).toBe('generic');
		});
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
