import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { defineConfig } from 'vite';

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
	}
});
