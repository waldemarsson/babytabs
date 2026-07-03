<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import { needsOnboarding, verifyMagicLink } from '$lib/auth';
	import { getCurrentHousehold } from '$lib/households';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'verifying' | 'success' | 'error';

	let status: Status = $state('verifying');
	let errorMessage: string = $state('');

	$effect(() => {
		const token = page.url.searchParams.get('token');

		if (!token) {
			status = 'error';
			errorMessage = t().auth.verify.missingToken;
			return;
		}

		verifyMagicLink(token)
			.then((me) => {
				status = 'success';
				if (needsOnboarding(me)) {
					goto(resolve('/onboarding'));
				} else {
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
				}
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});
</script>

<div class="screen">
	<div class="content">
		{#if status === 'verifying'}
			<p class="status">{t().auth.verify.verifying}</p>
		{:else if status === 'success'}
			<p class="status">{t().auth.verify.success}</p>
		{:else}
			<p role="alert" class="error">{errorMessage}</p>
			<Button variant="text" onclick={() => goto(resolve('/login'))}
				>{t().auth.verify.requestNewLink}</Button
			>
		{/if}
	</div>
</div>

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		align-items: center;
		justify-content: center;
		gap: 16px;
		padding: 0 28px;
		text-align: center;
	}

	.status {
		font-size: 15px;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.error {
		font-size: 14.5px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
