<script lang="ts">
	import '#lib/styles/global.css';
	import { isOnline, setOnline } from '#lib/online.svelte.js';
	import { isUnreachable } from '#lib/unreachable.svelte.js';
	import UnreachableScreen from '#lib/components/UnreachableScreen.svelte';

	let { children } = $props();
</script>

<!-- Function binding rather than a listener effect: `bind:online` seeds from `navigator.onLine`
     on mount and tracks the online/offline events itself, and the getter/setter pair keeps the
     flag in the shared module every other screen reads it from. -->
<svelte:window bind:online={isOnline, setOnline} />

<svelte:head>
	<link rel="icon" href="/icon.png" />
</svelte:head>

<!-- The second entry point to the recovery screen. `+error.svelte` covers what SvelteKit's
     boundary catches; the route guards cannot reach it, because a rejected promise inside
     `onMount`/`$effect` is caught by no boundary Svelte has. They set the shared flag instead and
     it surfaces here. -->
{#if isUnreachable()}
	<UnreachableScreen />
{:else}
	{@render children()}
{/if}
