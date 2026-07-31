import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { playwright } from '@vitest/browser-playwright';
// From 'vitest/config', not 'vite' — the plain vite `defineConfig` doesn't type the `test` key.
import { defineConfig } from 'vitest/config';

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
		// the browser. Everything under `components/` is a component test; everything else is not.
		//
		// Both projects pin the zone to Europe/Stockholm, or `greeting`/`formatClockTime`/
		// `toDatetimeLocalValue`/`formatBabyAge` and the local-day bucketing in
		// `today-view-model.ts` pass on a developer's machine and fail on CI's UTC runner.
		// Deliberately *not* UTC: those reconciliations are all no-ops at UTC, so a UTC-pinned
		// suite would never exercise them. `projects` don't inherit a root-level `env`, and the
		// browser needs its own pin besides — see each project below.
		projects: [
			{
				extends: true,
				test: {
					name: 'unit',
					include: ['src/**/*.test.ts'],
					exclude: ['src/lib/components/**'],

					// Node, not jsdom: this project covers the framework-free logic in
					// `src/lib/*.ts` only. Nothing in it touches the DOM — i18n/state.svelte.ts
					// already guards `typeof localStorage` — so jsdom stays out of the dependency
					// tree entirely; component tests get a real browser instead (below).
					environment: 'node',
					env: { TZ: 'Europe/Stockholm' }
				}
			},
			{
				extends: true,
				test: {
					name: 'component',
					include: ['src/lib/components/**/*.test.ts'],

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
							// time silently ran at UTC until this was added. Keep the two in sync.
							contextOptions: { timezoneId: 'Europe/Stockholm' }
						}),
						headless: true,
						instances: [{ browser: 'chromium' }]
					},
					// Still set, for the Node half of the run (test files are transformed and the
					// non-browser globals evaluated there).
					env: { TZ: 'Europe/Stockholm' }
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
