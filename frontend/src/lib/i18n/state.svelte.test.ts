import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { getAvailableLocales, getLocale, getLocaleTag, setLocale } from '#lib/i18n/state.svelte.js';

const STORAGE_KEY = 'babytabs-locale';

/** Minimal in-memory stand-in for the browser's localStorage — the suite runs in node, where the
 *  real one doesn't exist (the module under test guards on exactly that). */
function fakeStorage(initial: Record<string, string> = {}) {
	const store = new Map(Object.entries(initial));
	return {
		getItem: (key: string) => store.get(key) ?? null,
		setItem: (key: string, value: string) => void store.set(key, value),
		removeItem: (key: string) => void store.delete(key),
		clear: () => store.clear(),
		key: (index: number) => [...store.keys()][index] ?? null,
		get length() {
			return store.size;
		}
	};
}

describe('locale registry', () => {
	it('lists every registered locale', () => {
		expect(getAvailableLocales()).toEqual(['en']);
	});

	it('maps the locale to a BCP-47 tag for Intl calls', () => {
		expect(getLocaleTag()).toBe('en-US');
	});

	it('defaults to en when nothing is stored', () => {
		expect(getLocale()).toBe('en');
	});
});

describe('setLocale', () => {
	afterEach(() => {
		vi.unstubAllGlobals();
	});

	it('persists the choice', () => {
		const storage = fakeStorage();
		vi.stubGlobal('localStorage', storage);

		setLocale('en');

		expect(storage.getItem(STORAGE_KEY)).toBe('en');
		expect(getLocale()).toBe('en');
	});

	it('still sets the locale when there is no storage to persist to', () => {
		expect(() => setLocale('en')).not.toThrow();
		expect(getLocale()).toBe('en');
	});
});

// These need a fresh module instance: the initial locale is read once, at import time.
describe('initial locale', () => {
	beforeEach(() => {
		vi.resetModules();
	});

	afterEach(() => {
		vi.unstubAllGlobals();
	});

	it('restores a stored locale', async () => {
		vi.stubGlobal('localStorage', fakeStorage({ [STORAGE_KEY]: 'en' }));

		const state = await import('#lib/i18n/state.svelte.js');

		expect(state.getLocale()).toBe('en');
	});

	it('falls back to en when the stored value is not a registered locale', async () => {
		vi.stubGlobal('localStorage', fakeStorage({ [STORAGE_KEY]: 'klingon' }));

		const state = await import('#lib/i18n/state.svelte.js');

		expect(state.getLocale()).toBe('en');
	});
});
