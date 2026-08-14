<script lang="ts">
	import { page } from '$app/state';
	import ErrorScreen from '#lib/components/ErrorScreen.svelte';

	// A pure adapter over `page` — a SvelteKit route component may not declare custom props, so all
	// the behavior (and its tests) live in `ErrorScreen.svelte`.
	//
	// The defaults matter: this boundary catches whatever reaches it, including errors that never
	// passed through `hooks.client.ts` and so carry no `kind`. Falling back to `generic` keeps the
	// status and message on screen; `ErrorScreen`'s probe upgrades it to the outage screen if the
	// server turns out to be unreachable after all.
</script>

<ErrorScreen
	status={page.status}
	message={page.error?.message ?? ''}
	kind={page.error?.kind ?? 'generic'}
/>
