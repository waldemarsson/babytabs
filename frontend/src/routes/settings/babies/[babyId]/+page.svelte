<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import BabyForm from '#lib/components/BabyForm.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Button from '#lib/components/Button.svelte';
	import { requireOnboardedUser } from '#lib/guard.js';
	import { removeBaby, updateBaby } from '#lib/babies.js';
	import { getCurrentHousehold, type AvatarColor } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	let status: Status = $state('loading');
	let babyId = $state('');
	let name = $state('');
	let birthDate = $state('');
	let dueDate = $state<string | null>(null);
	let avatarColor: AvatarColor = $state('sage');
	let errorMessage = $state('');
	let removePending = $state(false);
	let confirmingRemove = $state(false);

	$effect(() => {
		requireOnboardedUser()
			.then(async (result) => {
				if (!result) return;
				const id = page.params.babyId;
				if (!id) {
					goto(resolve('/settings/babies'));
					return;
				}
				const household = await getCurrentHousehold();
				if (!household) {
					goto(resolve('/onboarding/household'));
					return;
				}
				const baby = household.babies.find((existing) => existing.id === id);
				if (!baby) {
					goto(resolve('/settings/babies'));
					return;
				}
				babyId = baby.id;
				name = baby.name;
				birthDate = baby.birthDate;
				dueDate = baby.dueDate;
				avatarColor = baby.avatarColor;
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	async function handleSave(values: {
		name: string;
		birthDate: string;
		dueDate: string | null;
		avatarColor: AvatarColor;
	}): Promise<void> {
		status = 'saving';
		errorMessage = '';
		try {
			await updateBaby(babyId, values.name, values.birthDate, values.dueDate, values.avatarColor);
			goto(resolve('/settings/babies'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'ready';
		}
	}

	async function confirmRemove(): Promise<void> {
		removePending = true;
		errorMessage = '';
		try {
			await removeBaby(babyId);
			goto(resolve('/settings/babies'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			removePending = false;
			confirmingRemove = false;
		}
	}

	function goBack(): void {
		goto(resolve('/settings/babies'));
	}
</script>

{#if status === 'ready' || status === 'saving'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().settings.editBaby.title} onback={goBack} />

			<BabyForm
				bind:name
				bind:birthDate
				bind:dueDate
				bind:avatarColor
				onSubmit={handleSave}
				submitLabel={t().settings.editBaby.saveChanges}
				pending={status === 'saving'}
				{errorMessage}
			/>

			{#if confirmingRemove}
				<div class="inline-confirm-wrap">
					<p class="confirm-prompt">{t().settings.editBaby.removeConfirmPrompt}</p>
					<div class="inline-confirm">
						<button
							type="button"
							class="cancel"
							onclick={() => (confirmingRemove = false)}
							disabled={removePending}
						>
							{t().common.cancel}
						</button>
						<Button variant="danger" pending={removePending} onclick={confirmRemove}>
							{t().settings.editBaby.removeBaby}
						</Button>
					</div>
				</div>
			{:else}
				<Button variant="danger" onclick={() => (confirmingRemove = true)}>
					{t().settings.editBaby.removeBaby}
				</Button>
			{/if}
		</div>
	</div>
{:else if status === 'error'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().settings.editBaby.title} onback={goBack} />
			<p role="alert" class="error">{errorMessage}</p>
		</div>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 14px;
		padding: 24px 20px 40px;
	}

	.inline-confirm-wrap {
		display: flex;
		flex-direction: column;
		gap: 8px;
	}

	.confirm-prompt {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.inline-confirm {
		display: flex;
		align-items: center;
		gap: 10px;
	}

	.cancel {
		background: none;
		border: 1px solid rgba(255, 255, 255, 0.2);
		color: var(--color-text-primary);
		border-radius: var(--radius-pill);
		padding: 14px 18px;
		font-size: 13px;
		font-weight: 600;
		cursor: pointer;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
