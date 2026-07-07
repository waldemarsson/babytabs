// Runes-based i18n: a $state locale + a t() reader over the active dictionary. No external
// library — a plain $state source of truth plus plain functions, same shape as this app's other
// shared state modules. Only 'en' exists today; adding a locale means adding a file under locales/
// whose default export
// satisfies Dictionary and registering it below.
import { en, type Dictionary } from './locales/en';

const locales = { en } satisfies Record<string, Dictionary>;

export type Locale = keyof typeof locales;

const LOCALE_TAGS: Record<Locale, string> = {
	en: 'en-US'
};

/** All registered locale codes — used by the Account screen's language picker. */
export function getAvailableLocales(): Locale[] {
	return Object.keys(locales) as Locale[];
}

const STORAGE_KEY = 'babytabs-locale';

function isLocale(value: string): value is Locale {
	return value in locales;
}

function loadInitialLocale(): Locale {
	if (typeof localStorage !== 'undefined') {
		const stored = localStorage.getItem(STORAGE_KEY);
		if (stored && isLocale(stored)) return stored;
	}
	return 'en';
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
