<script lang="ts">
	import { goto } from '$app/navigation';
	import { getMe, needsOnboarding, updateName } from '$lib/auth';

	type Status = 'loading' | 'idle' | 'saving' | 'error';

	let name = $state('');
	let status: Status = $state('loading');
	let errorMessage = $state('');

	$effect(() => {
		getMe()
			.then((me) => {
				if (!me) {
					goto('/login');
					return;
				}

				if (!needsOnboarding(me)) {
					goto('/');
					return;
				}

				status = 'idle';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	async function submit(event: SubmitEvent) {
		event.preventDefault();
		status = 'saving';
		errorMessage = '';

		try {
			await updateName(name);
			goto('/');
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}
</script>

<h1>Finish onboarding</h1>

{#if status === 'loading'}
	<p>Loading…</p>
{:else}
	<!-- Form stays visible for 'idle', 'saving', and 'error' alike: on 'error' the user retries
	     in place (status flips back to 'saving' then either succeeds or re-shows the message
	     below), no separate reset step needed. -->
	<p>Choose a display name to continue.</p>
	<form onsubmit={submit}>
		<label for="name">Name</label>
		<input id="name" type="text" required bind:value={name} disabled={status === 'saving'} />
		<button type="submit" disabled={status === 'saving' || !name.trim()}>
			{status === 'saving' ? 'Saving…' : 'Continue'}
		</button>
	</form>
{/if}

{#if status === 'error'}
	<p role="alert">{errorMessage}</p>
{/if}
