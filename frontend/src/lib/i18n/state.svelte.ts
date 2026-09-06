// Runes-based i18n: a $state locale + a t() reader over the active dictionary. No external
// library — a plain $state source of truth plus plain functions, same shape as this app's other
// shared state modules. Adding a locale means adding a file under locales/ whose default export
// satisfies Dictionary, then registering it in all three maps below (the compiler enforces that
// each one gains an entry, so a half-registered locale doesn't build).
import { en, type Dictionary } from './locales/en';
import { sv } from './locales/sv';

const locales = { en, sv } satisfies Record<string, Dictionary>;

export type Locale = keyof typeof locales;

/** Swedish, not English: BabyTabs is a Swedish household app — it resolves every calendar day in
 *  `Europe/Stockholm` (see `app-timezone.ts`) — so Swedish is the right thing to show someone who
 *  has expressed no preference at all. This is only the *unauthenticated* default, though; once
 *  `getMe()` resolves, the signed-in user's saved `language` takes over (see `auth.ts`), so an
 *  existing account that stored `en` keeps English rather than being switched underneath them. */
const DEFAULT_LOCALE: Locale = 'sv';

const LOCALE_TAGS: Record<Locale, string> = {
	en: 'en-US',
	sv: 'sv-SE'
};

/** Each locale named in itself, for the Account screen's language picker — so an option stays
 *  readable to the person looking for it no matter which locale is currently active. Hand-written
 *  rather than taken from `Intl.DisplayNames`, whose wording varies by browser and ICU version. */
const LOCALE_NAMES: Record<Locale, string> = {
	en: 'English',
	sv: 'Svenska'
};

/** All registered locale codes — used by the Account screen's language picker. */
export function getAvailableLocales(): Locale[] {
	return Object.keys(locales) as Locale[];
}

/** The locale's own name for itself, for display in the language picker. */
export function getLocaleName(locale: Locale): string {
	return LOCALE_NAMES[locale];
}

const STORAGE_KEY = 'babytabs-locale';

function isLocale(value: string): value is Locale {
	return value in locales;
}

/** Narrows an arbitrary string (an API `language` field, a stored value) to a registered locale.
 *  Exported so callers can check before calling `setLocale`, which only accepts a `Locale`. */
export function toLocale(value: string): Locale | null {
	return isLocale(value) ? value : null;
}

function loadInitialLocale(): Locale {
	if (typeof localStorage !== 'undefined') {
		const stored = localStorage.getItem(STORAGE_KEY);
		if (stored && isLocale(stored)) return stored;
	}
	return DEFAULT_LOCALE;
}

const i18n = $state({ locale: loadInitialLocale() });

export function setLocale(locale: Locale): void {
	i18n.locale = locale;
	if (typeof localStorage !== 'undefined') {
		localStorage.setItem(STORAGE_KEY, locale);
	}
}

export function getLocale(): Locale {
	return i18n.locale;
}

/** BCP-47 tag for the active locale, for Intl/toLocaleString calls. */
export function getLocaleTag(): string {
	return LOCALE_TAGS[i18n.locale];
}

/** Returns the active locale's dictionary. Call it fresh at each use site (e.g. `t().today.title`)
 *  rather than destructuring once, so reads stay reactive to locale changes. */
export function t(): Dictionary {
	return locales[i18n.locale];
}
