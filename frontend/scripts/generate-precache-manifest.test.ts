import { describe, expect, it } from 'vitest';
// @ts-expect-error — plain-JS build script, deliberately not part of the app's TS program.
import { buildPrecacheList } from './generate-precache-manifest.mjs';

/** A realistic slice of a SvelteKit static build. */
const BUILD_FILES = [
	'index.html',
	'manifest.json',
	'sw.js',
	'icon.png',
	'icons/icon-192.png',
	'robots.txt',
	'_app/version.json',
	'_app/immutable/entry/start.Bej8i_Uo.js',
	'_app/immutable/entry/app.wvI6vHdX.js',
	'_app/immutable/nodes/0.BfqjaZDA.js',
	'_app/immutable/nodes/12.BD-yahBa.js',
	'_app/immutable/chunks/g6RaJr5X.js',
	'_app/immutable/assets/0.BJ2LNlHv.css'
];

describe('buildPrecacheList', () => {
	// The whole point: a route chunk the user has never visited must already be in the cache when
	// the server goes away. Scraping index.html found the entry chunks only, which is the bug.
	it('includes every route node, shared chunk and stylesheet from the build', () => {
		const manifest = buildPrecacheList(BUILD_FILES);

		expect(manifest).toEqual(
			expect.arrayContaining([
				'/_app/immutable/nodes/0.BfqjaZDA.js',
				'/_app/immutable/nodes/12.BD-yahBa.js',
				'/_app/immutable/chunks/g6RaJr5X.js',
				'/_app/immutable/entry/start.Bej8i_Uo.js',
				'/_app/immutable/entry/app.wvI6vHdX.js',
				'/_app/immutable/assets/0.BJ2LNlHv.css'
			])
		);
	});

	it('includes the shell, which is what a navigation falls back to', () => {
		expect(buildPrecacheList(BUILD_FILES)).toEqual(expect.arrayContaining(['/', '/index.html']));
	});

	it('leaves out everything outside the immutable build output', () => {
		const manifest = buildPrecacheList(BUILD_FILES);

		expect(manifest).not.toContain('/sw.js');
		expect(manifest).not.toContain('/_app/version.json');
		expect(manifest).not.toContain('/icon.png');
	});

	// A manifest that lists itself would have the worker cache a copy of its own instructions.
	it('never lists the manifest it generates', () => {
		const manifest = buildPrecacheList([...BUILD_FILES, 'precache-manifest.json']);

		expect(manifest).not.toContain('/precache-manifest.json');
	});

	it('leaves out source maps, which no user loads', () => {
		const manifest = buildPrecacheList([...BUILD_FILES, '_app/immutable/nodes/0.BfqjaZDA.js.map']);

		expect(manifest).not.toContain('/_app/immutable/nodes/0.BfqjaZDA.js.map');
	});

	it('emits absolute same-origin paths, since the worker fetches them by URL', () => {
		for (const url of buildPrecacheList(BUILD_FILES)) {
			expect(url.startsWith('/')).toBe(true);
		}
	});

	// The manifest is committed to no repo but does show up in deploy diffs; stable ordering keeps
	// a rebuild from looking like a change.
	it('orders assets deterministically regardless of directory-read order', () => {
		const shuffled = [...BUILD_FILES].reverse();

		expect(buildPrecacheList(shuffled)).toEqual(buildPrecacheList(BUILD_FILES));
	});

	it('still returns the shell when handed no assets at all', () => {
		expect(buildPrecacheList([])).toEqual(['/', '/index.html']);
	});
});
