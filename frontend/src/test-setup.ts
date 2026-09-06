// Pins every test to `en`, on both projects.
//
// The app itself defaults to `sv` for a visitor who has expressed no preference (see
// `i18n/state.svelte.ts`), but the suite deliberately does not inherit that default. `en.ts` is the
// reference dictionary — the one whose shape defines `Dictionary` and whose copy the ~39 files
// asserting rendered text were written against — so pinning here keeps those assertions testing
// what they were written to test, instead of turning every one of them into a second, redundant
// copy of the Swedish dictionary.
//
// This does not hide the default: `i18n/state.svelte.test.ts` re-imports the module with
// `vi.resetModules()` and a stubbed `localStorage`, which reads the real initial locale on a fresh
// instance that this pin has never touched. Swedish rendering is covered there and in the targeted
// locale tests, not by re-translating the whole suite.
import { beforeEach } from 'vitest';
import { setLocale } from '#lib/i18n/state.svelte.js';

beforeEach(() => {
	setLocale('en');
});
