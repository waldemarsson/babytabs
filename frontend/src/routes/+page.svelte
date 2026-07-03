<script lang="ts">
	import { goto } from '$app/navigation';
	import { getMe, logout, needsOnboarding, type MeResponse } from '$lib/auth';

	type Status = 'loading' | 'ok' | 'error';

	let status: Status = $state('loading');
	let detail: string = $state('');
	let me: MeResponse | null = $state(null);

	$effect(() => {
		fetch('/api/v1/health/live')
			.then(async (res) => {
				detail = await res.text();
				status = res.ok ? 'ok' : 'error';
			})
			.catch((err) => {
				detail = err instanceof Error ? err.message : String(err);
				status = 'error';
			});

		getMe()
			.then((result) => {
				if (result && needsOnboarding(result)) {
					goto('/onboarding');
					return;
				}

				me = result;
			})
			.catch(() => (me = null));
	});

	async function handleLogout() {
		await logout();
		me = null;
	}
</script>

<h1>BabyTabs</h1>

<p>API health check: <strong>{status}</strong></p>
{#if detail}
	<pre>{detail}</pre>
{/if}

{#if me}
	<p>Signed in as <strong>{me.email}</strong>. <button onclick={handleLogout}>Log out</button></p>
{:else}
	<p><a href="/login">Log in / sign up</a></p>
{/if}
