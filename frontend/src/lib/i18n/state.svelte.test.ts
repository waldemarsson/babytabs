import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
	getAvailableLocales,
	getLocale,
	getLocaleName,
	getLocaleTag,
	setLocale,
	toLocale
} from '#lib/i18n/state.svelte.js';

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
		expect(getAvailableLocales()).toEqual(['en', 'sv']);
	});

	// Every registered locale needs an entry in all three maps (tags, names, dictionaries) or the
	// picker renders `undefined` and Intl silently falls back to the host locale. Driven off
	// `getAvailableLocales()` rather than a hardcoded pair so a third locale can't be half-added.
	it('maps every locale to a BCP-47 tag for Intl calls', () => {
		const tags = getAvailableLocales().map((locale) => {
			setLocale(locale);
			return getLocaleTag();
		});

		expect(tags).toEqual(['en-US', 'sv-SE']);
	});

	it('names every locale in its own language, for the picker', () => {
		expect(getAvailableLocales().map(getLocaleName)).toEqual(['English', 'Svenska']);
	});
});

describe('toLocale', () => {
	it('narrows a registered code', () => {
		expect(toLocale('sv')).toBe('sv');
		expect(toLocale('en')).toBe('en');
	});

	// The guard in front of every server-supplied `language` — a code the API accepts but this
	// build has no dictionary for must not become the active locale.
	it('rejects anything unregistered', () => {
		expect(toLocale('klingon')).toBeNull();
		expect(toLocale('')).toBeNull();
	});
});

describe('setLocale', () => {
	afterEach(() => {
		vi.unstubAllGlobals();
	});

	it('persists the choice', () => {
		const storage = fakeStorage();
		vi.stubGlobal('localStorage', storage);

		setLocale('sv');

		expect(storage.getItem(STORAGE_KEY)).toBe('sv');
		expect(getLocale()).toBe('sv');
	});

	it('still sets the locale when there is no storage to persist to', () => {
		expect(() => setLocale('sv')).not.toThrow();
		expect(getLocale()).toBe('sv');
	});
});

// These need a fresh module instance: the initial locale is read once, at import time. The fresh
// instance is also what makes these immune to the suite-wide `en` pin in `src/test-setup.ts` —
// that pin calls `setLocale` on the *already-imported* module, which `vi.resetModules()` discards,
// so what is asserted below is the real unconfigured default and not the harness's.
describe('initial locale', () => {
	beforeEach(() => {
		vi.resetModules();
	});

	afterEach(() => {
		vi.unstubAllGlobals();
	});

	// The app's default for someone who has expressed no preference at all — a Swedish household
	// app, so Swedish. A signed-in user's saved `language` overrides this later (see `auth.ts`).
	it('defaults to sv when nothing is stored', async () => {
		vi.stubGlobal('localStorage', fakeStorage());

		const state = await import('#lib/i18n/state.svelte.js');

		expect(state.getLocale()).toBe('sv');
	});

	it('defaults to sv when there is no storage at all', async () => {
		vi.stubGlobal('localStorage', undefined);

		const state = await import('#lib/i18n/state.svelte.js');

		expect(state.getLocale()).toBe('sv');
	});

	// The stored value wins over the default in both directions — including back to `en`, which is
	// the case that matters: an account that chose English must not be flipped by the new default.
	it('restores a stored locale', async () => {
		vi.stubGlobal('localStorage', fakeStorage({ [STORAGE_KEY]: 'en' }));

		const state = await import('#lib/i18n/state.svelte.js');

		expect(state.getLocale()).toBe('en');
	});

	it('falls back to the default when the stored value is not a registered locale', async () => {
		vi.stubGlobal('localStorage', fakeStorage({ [STORAGE_KEY]: 'klingon' }));

		const state = await import('#lib/i18n/state.svelte.js');

		expect(state.getLocale()).toBe('sv');
	});
});
