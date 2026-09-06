import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { playwright } from '@vitest/browser-playwright';
// From 'vitest/config', not 'vite' — the plain vite `defineConfig` doesn't type the `test` key.
import { defineConfig } from 'vitest/config';

/**
 * The zone the test *device* pretends to be in — the viewer's phone, not the app.
 *
 * Deliberately a zone the app never uses. The app resolves every calendar day and clock time in
 * `Europe/Stockholm` no matter where the device is (`src/lib/app-timezone.ts`), and while the
 * harness was pinned to Stockholm too, that was unfalsifiable: code correctly pinning the app zone
 * and code wrongly reading the device zone produced byte-identical output, so the assertions proved
 * nothing. Moving the device somewhere else forces the two apart.
 *
 * Auckland specifically because it is a different calendar *date* from Stockholm for ~10 hours a
 * day and inverts DST phase, so a device-zone leak fails as a wrong date rather than a
 * plausible-looking wrong hour. Flipping to it turned 13 passing tests red, each a real leak.
 *
 * Test expectations therefore come in two flavours — see the header of `src/lib/format.test.ts`:
 *   - Stockholm for anything app-pinned (`formatClockTime`, `formatBabyAge`, `appDateString`, …)
 *   - Auckland for the three intentionally device-local ones (`greeting`, `toDatetimeLocalValue`,
 *     `fromDatetimeLocalValue`)
 *
 * So a date test failing by a day is usually a real bug, not a wrong pin. Don't "fix" it by moving
 * this back to Stockholm — that only re-hides whatever it caught.
 */
const TEST_DEVICE_ZONE = 'Pacific/Auckland';

export default defineConfig({
	plugins: [
		sveltekit({
			compilerOptions: {
				// Force runes mode for the project, except for libraries. Can be removed in svelte 6.
				runes: ({ filename }) =>
					filename.split(/[/\\]/).includes('node_modules') ? undefined : true
			},

			// Static SPA build (see docs/architecture.md): output goes straight into the .NET
			// backend's wwwroot so T3's UseStaticFiles/UseDefaultFiles serves it with no copy
			// step needed in T6's Dockerfile.
			adapter: adapter({
				pages: '../backend/BabyTabs.Api/wwwroot',
				assets: '../backend/BabyTabs.Api/wwwroot',
				fallback: 'index.html',
				precompress: false,
				strict: true
			})
		})
	],
	server: {
		// Proxy API calls to the .NET backend during `npm run dev` (see Properties/launchSettings.json).
		proxy: {
			'/api': {
				target: 'http://localhost:5039',
				changeOrigin: true
			}
		}
	},

	test: {
		// Two projects, split by directory rather than by filename suffix. The obvious suffix
		// (`*.svelte.test.ts`) is already taken: the naming convention gives a `.svelte.ts` rune
		// module its full name back, so `i18n/state.svelte.ts` tests as
		// `i18n/state.svelte.test.ts` — a node test that a `*.svelte.test.ts` glob would drag into
		// the browser. Anything that renders a component — `components/` and route `+page.svelte`
		// files under `routes/` — is a component test; everything else is not.
		//
		// Both projects pin the device zone to TEST_DEVICE_ZONE (see its comment for why it isn't
		// the app's own zone), which also keeps a run reproducible between a developer's machine
		// and CI. It has to be set per project and in two different shapes: `projects` don't
		// inherit a root-level `env`, and the browser needs its own pin besides — see below.
		projects: [
			{
				extends: true,
				test: {
					name: 'unit',
					// `scripts/` too: the build-time precache generator is plain Node logic with no
					// DOM, so it belongs in this project rather than going untested for living
					// outside `src/`.
					include: ['src/**/*.test.ts', 'scripts/**/*.test.ts'],
					exclude: ['src/lib/components/**', 'src/routes/**'],

					// Node, not jsdom: this project covers the framework-free logic in
					// `src/lib/*.ts` only. Nothing in it touches the DOM — i18n/state.svelte.ts
					// already guards `typeof localStorage` — so jsdom stays out of the dependency
					// tree entirely; component tests get a real browser instead (below).
					environment: 'node',
					// The Node process is the "device" for this project.
					env: { TZ: TEST_DEVICE_ZONE },
					// Pins the locale to `en`; see the file's own header for why the suite doesn't
					// inherit the app's Swedish default.
					setupFiles: ['./src/test-setup.ts']
				}
			},
			{
				extends: true,
				test: {
					name: 'component',
					include: ['src/lib/components/**/*.test.ts', 'src/routes/**/*.test.ts'],

					// A real browser, not jsdom. The components worth testing here are driven by
					// pointer gestures and real layout (PullToRefresh walks scroll containers;
					// the Today timeline's long-press has a px move tolerance), and asserting
					// those against a DOM simulation would be testing the simulation.
					browser: {
						enabled: true,
						// Vitest 4 split the browser providers into their own packages, so this is
						// the `playwright()` factory rather than the `'playwright'` string older
						// docs and examples still show.
						provider: playwright({
							// The zone the *rendered component* sees. `test.env.TZ` below cannot do
							// this job: it sets the variable on the Node process, and the browser is
							// a separate process that never reads it — a component asserting a clock
							// time silently ran at UTC until this was added. Both must be set.
							contextOptions: { timezoneId: TEST_DEVICE_ZONE }
						}),
						headless: true,
						instances: [{ browser: 'chromium' }]
					},
					// Still set, for the Node half of the run (test files are transformed and the
					// non-browser globals evaluated there).
					env: { TZ: TEST_DEVICE_ZONE },
					// Same locale pin as the unit project — this one runs inside the browser, where
					// it also clears any `babytabs-locale` a previous file left in localStorage.
					setupFiles: ['./src/test-setup.ts']
				}
			}
		],

		coverage: {
			provider: 'v8',
			include: ['src/lib/**/*.ts'],
			// Excluded as data, not logic: the locale dictionaries are strings and template
			// functions, and `types.ts`/`index.ts` are declarations only.
			exclude: [
				'src/lib/**/*.test.ts',
				'src/lib/i18n/locales/**',
				'src/lib/types.ts',
				'src/lib/index.ts'
			]
		}
	}
});
