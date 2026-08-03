<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { page } from '$app/state';

	$effect(() => {
		const weightId = page.params.weightId;
		if (!weightId) return;
		const target = `${resolve('/charts/weight/[weightId]', { weightId })}${page.url.search}`;
		// The route portion is resolved above; retain the legacy URL's query verbatim for the edit form.
		// eslint-disable-next-line svelte/no-navigation-without-resolve
		goto(target, {
			replaceState: true
		});
	});
</script>
