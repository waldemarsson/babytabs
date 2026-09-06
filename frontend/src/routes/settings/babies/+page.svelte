<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '#lib/components/Avatar.svelte';
	import BabyForm from '#lib/components/BabyForm.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import { requireOnboardedUser } from '#lib/guard.js';
	import { addBaby } from '#lib/babies.js';
	import { getCurrentHousehold, type AvatarColor, type HouseholdBaby } from '#lib/households.js';
	import { formatBabyAge, formatBirthDate } from '#lib/format.js';
	import { appDateString } from '#lib/app-timezone.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'error';

	let status: Status = $state('loading');
	let babies: HouseholdBaby[] = $state([]);
	let errorMessage = $state('');
	let addingBaby = $state(false);
	let addPending = $state(false);
	let addErrorMessage = $state('');
	let newName = $state('');
	let newBirthDate = $state(appDateString(new Date()));
	let newDueDate = $state<string | null>(null);
	let newAvatarColor: AvatarColor = $state('sage');
	const now = new Date();

	$effect(() => {
		requireOnboardedUser()
			.then(async (result) => {
				if (!result) return;
				await refresh();
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	async function refresh(): Promise<void> {
		const household = await getCurrentHousehold();
		if (!household) {
			goto(resolve('/onboarding/household'));
			return;
		}
		babies = household.babies;
	}

	function goToBaby(babyId: string): void {
		goto(resolve('/settings/babies/[babyId]', { babyId }));
	}

	function goBack(): void {
		goto(resolve('/settings'));
	}

	function openAddForm(): void {
		newName = '';
		newBirthDate = appDateString(new Date());
		newDueDate = null;
		newAvatarColor = 'sage';
		addErrorMessage = '';
		addingBaby = true;
	}

	function cancelAddForm(): void {
		addingBaby = false;
	}

	async function handleAddBaby(values: {
		name: string;
		birthDate: string;
		dueDate: string | null;
		avatarColor: AvatarColor;
	}): Promise<void> {
		addPending = true;
		addErrorMessage = '';
		try {
			await addBaby(values.name, values.birthDate, values.dueDate, values.avatarColor);
			addingBaby = false;
			await refresh();
		} catch (err) {
			addErrorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			addPending = false;
		}
	}
</script>

{#if status === 'ready'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().settings.babies.title} onback={goBack} />

			<div class="baby-list">
				{#each babies as baby (baby.id)}
					<button class="baby-card" onclick={() => goToBaby(baby.id)}>
						<Avatar initial={baby.name[0]?.toUpperCase() ?? '?'} size={44} />
						<div class="baby-text">
							<div class="baby-name">{baby.name}</div>
							<div class="baby-meta">
								{t().settings.babies.born(
									formatBirthDate(baby.birthDate),
									formatBabyAge(baby.birthDate, now)
								)}
							</div>
						</div>
						<span class="chevron" aria-hidden="true">
							<svg width="8" height="14" viewBox="0 0 8 14">
								<path
									d="M1 1l6 6-6 6"
									stroke="var(--color-text-tertiary)"
									stroke-width="1.8"
									fill="none"
									stroke-linecap="round"
									stroke-linejoin="round"
								/>
							</svg>
						</span>
					</button>
				{/each}

				{#if !addingBaby}
					<button class="add-card" onclick={openAddForm}>
						{t().settings.babies.addBaby}
					</button>
				{/if}
			</div>

			{#if addingBaby}
				<div class="add-form-card">
					<BabyForm
						bind:name={newName}
						bind:birthDate={newBirthDate}
						bind:dueDate={newDueDate}
						bind:avatarColor={newAvatarColor}
						onSubmit={handleAddBaby}
						submitLabel={t().onboarding.baby.submit}
						pending={addPending}
						errorMessage={addErrorMessage}
					/>
					<button type="button" class="cancel-link" onclick={cancelAddForm} disabled={addPending}>
						{t().common.cancel}
					</button>
				</div>
			{/if}
		</div>
	</div>
{:else if status === 'error'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().settings.babies.title} onback={goBack} />
			<p role="alert" class="error">{errorMessage}</p>
		</div>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 18px;
		padding: 24px 20px 40px;
	}

	.baby-list {
		display: flex;
		flex-direction: column;
		gap: 12px;
	}

	.baby-card {
		background: var(--color-surface);
		border: none;
		border-radius: var(--radius-card);
		padding: 16px;
		display: flex;
		align-items: center;
		gap: 14px;
		cursor: pointer;
		text-align: left;
		width: 100%;
		color: inherit;
	}

	.baby-text {
		flex: 1;
		min-width: 0;
	}

	.baby-name {
		font-size: 15.5px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.baby-meta {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin-top: 2px;
	}

	.chevron {
		display: flex;
		flex-shrink: 0;
	}

	.add-card {
		background: none;
		border: 1.5px dashed rgba(255, 255, 255, 0.18);
		border-radius: var(--radius-card);
		padding: 18px;
		font-size: 14.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
		cursor: pointer;
		text-align: center;
	}

	.add-form-card {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		padding: 20px;
		display: flex;
		flex-direction: column;
		gap: 12px;
	}

	.cancel-link {
		background: none;
		border: none;
		color: var(--color-text-tertiary);
		font-size: 13px;
		font-weight: 600;
		cursor: pointer;
		align-self: center;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
