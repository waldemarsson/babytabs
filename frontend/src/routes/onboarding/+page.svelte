<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import TextField from '$lib/components/TextField.svelte';
	import { getMe, needsOnboarding, updateMe } from '$lib/auth';
	import { getCurrentHousehold } from '$lib/households';
	import { getLocale, t } from '$lib/i18n/state.svelte';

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
					getCurrentHousehold()
						.then((household) => {
							if (!household) {
								goto(resolve('/onboarding/household'));
								return;
							}

							goto(household.babies.length > 0 ? resolve('/') : resolve('/onboarding/baby'));
						})
						.catch((err) => {
							errorMessage = err instanceof Error ? err.message : String(err);
							status = 'error';
						});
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
			// UpdateMeRequest is a whole-profile replace (name+language+timezone together, no
			// partial patch) — the signed-in locale (localStorage default) and the browser's IANA
			// timezone become the server-persisted initial defaults for this first-login save.
			const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;
			await updateMe(name, getLocale(), timezone);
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
			<p>{t().common.loading}</p>
		</div>
	{:else}
		<!-- Form stays visible for 'idle', 'saving', and 'error' alike: on 'error' the user retries
		     in place (status flips back to 'saving' then either succeeds or re-shows the message
		     below), no separate reset step needed. -->
		<form class="content" onsubmit={submit}>
			<div class="copy">
				<h1>{t().onboarding.name.title}</h1>
				<p>{t().onboarding.name.subtitle}</p>
			</div>
			<div class="field-wrap">
				<TextField
					id="name"
					label={t().onboarding.name.fieldLabel}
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
			<Button
				type="submit"
				disabled={status === 'saving' || !name.trim()}
				pending={status === 'saving'}
			>
				{t().onboarding.name.submit}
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
