import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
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
		include: ['src/**/*.test.ts'],

		// Node, not jsdom: the unit suite covers the framework-free logic in `src/lib/*.ts` only
		// (see .trailmix/trail/frontend-unit-tests/spec-plan.md). Nothing under test touches the
		// DOM — i18n/state.svelte.ts already guards `typeof localStorage` — so jsdom stays out of
		// the dependency tree, and DOM wiring stays out of this suite.
		environment: 'node',

		// Pin the zone, or `greeting`/`formatClockTime`/`toDatetimeLocalValue`/`formatBabyAge`
		// pass on a developer's machine and fail on CI's UTC runner. Deliberately *not* UTC:
		// formatBabyAge reconciles a UTC calendar birth date against a local-time `now`, and at
		// UTC that reconciliation is a no-op, so a UTC-pinned suite would never exercise it.
		env: { TZ: 'Europe/Stockholm' },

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
