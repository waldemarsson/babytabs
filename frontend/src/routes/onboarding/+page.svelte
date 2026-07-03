<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import TextField from '$lib/components/TextField.svelte';
	import { getMe, needsOnboarding, updateName } from '$lib/auth';
	import { hasCompletedOnboarding } from '$lib/mock/state.svelte';

	type Status = 'loading' | 'idle' | 'saving' | 'error';

	let name = $state('');
	let status: Status = $state('loading');
	let errorMessage = $state('');

	$effect(() => {
		getMe()
			.then((me) => {
				if (!me) {
					goto(resolve('/login'));
					return;
				}

				if (!needsOnboarding(me)) {
					goto(hasCompletedOnboarding() ? resolve('/') : resolve('/onboarding/household'));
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
			goto(resolve('/onboarding/household'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}
</script>

<div class="screen">
	{#if status === 'loading'}
		<div class="loading">
			<p>Loading…</p>
		</div>
	{:else}
		<!-- Form stays visible for 'idle', 'saving', and 'error' alike: on 'error' the user retries
		     in place (status flips back to 'saving' then either succeeds or re-shows the message
		     below), no separate reset step needed. -->
		<form class="content" onsubmit={submit}>
			<div class="copy">
				<h1>What should we call you?</h1>
				<p>This appears next to things you log, so your partner knows who did what.</p>
			</div>
			<div class="field-wrap">
				<TextField
					id="name"
					label="First name"
					required
					bind:value={name}
					disabled={status === 'saving'}
					autocomplete="given-name"
				/>
			</div>

			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}

			<div class="spacer"></div>
			<Button type="submit" disabled={status === 'saving' || !name.trim()}>
				{status === 'saving' ? 'Saving…' : 'Continue'}
			</Button>
		</form>
	{/if}
</div>

<style>
	.loading {
		flex: 1;
		display: flex;
		align-items: center;
		justify-content: center;
		color: var(--color-text-secondary);
		font-size: 14.5px;
	}

	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 16px;
		padding: 70px 22px 40px;
	}

	.copy h1 {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin: 0 0 4px;
	}

	.copy p {
		font-size: 14px;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.field-wrap {
		margin-top: 4px;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}

	.spacer {
		flex: 1;
	}
</style>
