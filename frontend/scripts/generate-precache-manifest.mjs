// Emits the list of files the service worker should precache, after the static adapter has
// written the build.
//
// Why a build step and not derivation inside the worker: SvelteKit code-splits per route, so the
// build is ~30 route chunks plus shared chunks and their CSS, reachable only by walking a dynamic
// import graph. `sw.js` used to scrape `index.html`, which finds the entry chunks and nothing
// else — so any route the user had not already visited on the current deploy simply failed when
// the server was unreachable, which is the whole bug this trail is about. Reproducing that graph
// inside the worker would mean fetching and regex-parsing ~95 minified files at install, failing
// silently and partially whenever a path was missed. The build already knows the answer exactly.

import { readdir, writeFile } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { join, relative } from 'node:path';

/** Where the static adapter writes (see `vite.config.ts`). */
const BUILD_DIR = fileURLToPath(new URL('../../backend/BabyTabs.Api/wwwroot', import.meta.url));

/** Served at the site root, so `sw.js` fetches it as `/precache-manifest.json`. */
const MANIFEST_FILE = 'precache-manifest.json';

/** The shell itself. `/` as well as `/index.html`, since that is what a navigation falls back to. */
const SHELL_URLS = ['/', '/index.html'];

/**
 * Turns a list of build-relative file paths into the precache URL list.
 *
 * Pure and exported for testing — everything else here is filesystem plumbing.
 *
 * @param {string[]} files build-relative paths, e.g. `_app/immutable/nodes/3.abc.js`
 * @returns {string[]} absolute same-origin URLs: shell first, then assets sorted for a readable diff
 */
export function buildPrecacheList(files) {
	const assets = files
		// Only the immutable build output. Everything else under the web root is either the shell
		// (already listed), user-visible static files that are not needed to boot, or — critically —
		// the manifest this script itself writes, which must never precache itself.
		.filter((file) => file.startsWith('_app/immutable/'))
		// Source maps are debug-only and can outweigh the code they map; caching them would
		// multiply install cost for bytes no user ever loads.
		.filter((file) => /\.(?:js|css)$/.test(file))
		.map((file) => `/${file}`)
		.sort();

	return [...SHELL_URLS, ...assets];
}

/** @returns {Promise<string[]>} every file under `dir`, as paths relative to it, POSIX-separated. */
async function listFiles(dir) {
	const entries = await readdir(dir, { withFileTypes: true, recursive: true });
	return entries
		.filter((entry) => entry.isFile())
		.map((entry) => relative(dir, join(entry.parentPath, entry.name)).split(/[/\\]/).join('/'));
}

async function main() {
	const manifest = buildPrecacheList(await listFiles(BUILD_DIR));

	if (manifest.length === SHELL_URLS.length) {
		// The worker falls back safely to caching just the shell, so this would not break the app —
		// it would quietly reintroduce the original bug instead. Fail the build rather than ship it.
		throw new Error(
			`No _app/immutable assets found under ${BUILD_DIR} — the precache manifest would be empty.`
		);
	}

	await writeFile(join(BUILD_DIR, MANIFEST_FILE), JSON.stringify(manifest), 'utf8');
	console.log(`precache manifest: ${manifest.length} entries`);
}

// Only when run as a script, so importing `buildPrecacheList` in a test does not touch the disk.
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
	await main();
}
