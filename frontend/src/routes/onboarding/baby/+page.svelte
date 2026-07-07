<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import BabyForm from '$lib/components/BabyForm.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import { addBaby } from '$lib/babies';
	import { getCurrentHousehold, type AvatarColor } from '$lib/households';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	function todayIsoDate(): string {
		const now = new Date();
		const month = String(now.getMonth() + 1).padStart(2, '0');
		const day = String(now.getDate()).padStart(2, '0');
		return `${now.getFullYear()}-${month}-${day}`;
	}

	let status: Status = $state('loading');
	let name = $state('');
	let birthDate = $state(todayIsoDate());
	let avatarColor: AvatarColor = $state('sage');
	let errorMessage = $state('');

	$effect(() => {
		getMe()
			.then((me) => {
				if (!me) {
					goto(resolve('/login'));
					return;
				}
				if (needsOnboarding(me)) {
					goto(resolve('/onboarding'));
					return;
				}

				getCurrentHousehold()
					.then((household) => {
						if (!household) {
							goto(resolve('/onboarding/household'));
							return;
						}
						if (household.babies.length > 0) {
							goto(resolve('/'));
							return;
						}

						status = 'ready';
					})
					.catch((err) => {
						errorMessage = err instanceof Error ? err.message : String(err);
						status = 'error';
					});
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	async function handleSubmit(values: {
		name: string;
		birthDate: string;
		avatarColor: AvatarColor;
	}): Promise<void> {
		status = 'saving';
		errorMessage = '';
		try {
			await addBaby(values.name, values.birthDate, values.avatarColor);
			goto(resolve('/onboarding/invite'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}
</script>

{#if status !== 'loading'}
	<div class="screen">
		<div class="content">
			<div class="copy">
				<h1>{t().onboarding.baby.title}</h1>
				<p>{t().onboarding.baby.subtitle}</p>
			</div>
			<BabyForm
				bind:name
				bind:birthDate
				bind:avatarColor
				onSubmit={handleSubmit}
				submitLabel={t().onboarding.baby.submit}
				pending={status === 'saving'}
				errorMessage={status === 'error' ? errorMessage : ''}
			/>
		</div>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 14px;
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
</style>
