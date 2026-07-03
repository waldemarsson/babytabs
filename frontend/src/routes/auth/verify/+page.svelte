<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { needsOnboarding, verifyMagicLink } from '$lib/auth';

	type Status = 'verifying' | 'success' | 'error';

	let status: Status = $state('verifying');
	let errorMessage: string = $state('');

	$effect(() => {
		const token = page.url.searchParams.get('token');

		if (!token) {
			status = 'error';
			errorMessage = 'Missing token.';
			return;
		}

		verifyMagicLink(token)
			.then((me) => {
				status = 'success';
				goto(needsOnboarding(me) ? '/onboarding' : '/');
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});
</script>

<h1>Signing you in…</h1>

{#if status === 'verifying'}
	<p>Verifying your link…</p>
{:else if status === 'success'}
	<p>Signed in! Redirecting…</p>
{:else}
	<p role="alert">{errorMessage}</p>
	<p><a href="/login">Request a new link</a></p>
{/if}
