<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '$lib/components/Avatar.svelte';
	import BackButton from '$lib/components/BackButton.svelte';
	import { getMe, type MeResponse } from '$lib/auth';
	import { requireOnboardedUser } from '$lib/guard';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'error';

	let status: Status = $state('loading');
	let me: MeResponse | null = $state(null);
	let errorMessage = $state('');

	$effect(() => {
		requireOnboardedUser()
			.then(async (result) => {
				if (!result) return;
				// getMe() is cached (see auth.ts), so this is effectively free — requireOnboardedUser()
				// already fetched it once for the routing decision above.
				me = await getMe();
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	function goAccount(): void {
		goto(resolve('/settings/account'));
	}

	function goHousehold(): void {
		goto(resolve('/settings/household'));
	}

	function goBabies(): void {
		goto(resolve('/settings/babies'));
	}

	function goBack(): void {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready' && me}
	<div class="screen">
		<div class="content">
			<BackButton onclick={goBack} />
			<h1>{t().settings.home.title}</h1>

			<div class="identity-row">
				<Avatar initial={(me.name ?? me.email)[0]?.toUpperCase() ?? '?'} size={48} fontSize={18} />
				<div class="identity-text">
					<div class="identity-name">{me.name ?? me.email}</div>
					{#if me.name}
						<div class="identity-email">{me.email}</div>
					{/if}
				</div>
			</div>

			<div class="nav-card">
				<button class="nav-row" onclick={goAccount}>
					<span class="nav-label">{t().settings.home.account}</span>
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
				<button class="nav-row" onclick={goHousehold}>
					<span class="nav-label">{t().settings.home.household}</span>
					<span class="nav-value">
						{t().settings.home.householdCount(me.household?.memberCount ?? 0)}
					</span>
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
				<button class="nav-row" onclick={goBabies}>
					<span class="nav-label">{t().settings.home.babies}</span>
					<span class="nav-value">
						{t().settings.home.babiesCount(me.household?.babyCount ?? 0)}
					</span>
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
			</div>
		</div>
	</div>
{:else if status === 'error'}
	<div class="screen">
		<div class="content">
			<BackButton onclick={goBack} />
			<p role="alert" class="error">{errorMessage}</p>
		</div>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 20px;
		padding: 60px 20px 40px;
	}

	h1 {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin: 0;
	}

	.identity-row {
		display: flex;
		align-items: center;
		gap: 14px;
	}

	.identity-name {
		font-size: 16px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.identity-email {
		font-size: 13px;
		color: var(--color-text-secondary);
		margin-top: 2px;
	}

	.nav-card {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		overflow: hidden;
		display: flex;
		flex-direction: column;
	}

	.nav-row {
		background: none;
		border: none;
		border-bottom: 1px solid var(--color-divider);
		padding: 18px 20px;
		display: flex;
		align-items: center;
		gap: 10px;
		cursor: pointer;
		text-align: left;
		width: 100%;
		color: inherit;
	}

	.nav-row:last-child {
		border-bottom: none;
	}

	.nav-label {
		font-size: 15px;
		font-weight: 600;
		color: var(--color-text-primary);
		flex: 1;
	}

	.nav-value {
		font-size: 13px;
		color: var(--color-text-secondary);
	}

	.chevron {
		display: flex;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
