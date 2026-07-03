<script lang="ts">
	import '$lib/styles/global.css';
	import { initOnlineTracking } from '$lib/online.svelte';

	let { children } = $props();

	$effect(() => initOnlineTracking());
</script>

<svelte:head>
	<link rel="icon" href="/icon.png" />
</svelte:head>

{@render children()}
