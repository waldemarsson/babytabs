<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { getMe, needsOnboarding } from '$lib/auth';
	import { createHousehold, hasCompletedOnboarding } from '$lib/mock/state.svelte';
	import { t } from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let userName = '';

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
				if (hasCompletedOnboarding()) {
					goto(resolve('/'));
					return;
				}
				userName = me.name ?? '';
				status = 'ready';
			})
			.catch(() => goto(resolve('/login')));
	});

	function chooseCreate() {
		createHousehold(userName);
		goto(resolve('/onboarding/baby'));
	}

	function chooseJoin() {
		goto(resolve('/onboarding/join'));
	}
</script>

{#if status === 'ready'}
	<div class="screen">
		<div class="content">
			<div class="copy">
				<h1>{t().onboarding.household.title}</h1>
				<p>{t().onboarding.household.subtitle}</p>
			</div>

			<button class="option-row" onclick={chooseCreate}>
				<div class="option-icon sage">
					<svg width="20" height="20" viewBox="0 0 20 20">
						<rect x="9" y="3" width="2" height="14" fill="var(--color-sage)" />
						<rect x="3" y="9" width="14" height="2" fill="var(--color-sage)" />
					</svg>
				</div>
				<div class="option-text">
					<div class="option-title">{t().onboarding.household.createTitle}</div>
					<div class="option-subtitle">{t().onboarding.household.createSubtitle}</div>
				</div>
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
			</button>

			<button class="option-row" onclick={chooseJoin}>
				<div class="option-icon peach">
					<svg width="20" height="20" viewBox="0 0 20 20">
						<rect
							x="3"
							y="3"
							width="14"
							height="14"
							rx="4"
							fill="none"
							stroke="var(--color-peach)"
							stroke-width="2"
						/>
					</svg>
				</div>
				<div class="option-text">
					<div class="option-title">{t().onboarding.household.joinTitle}</div>
					<div class="option-subtitle">{t().onboarding.household.joinSubtitle}</div>
				</div>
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
			</button>
		</div>
	</div>
{/if}

<style>
	.content {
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
		margin: 0 0 10px;
	}

	.option-row {
		background: var(--color-surface);
		border: none;
		border-radius: 22px;
		padding: 20px;
		display: flex;
		align-items: center;
		gap: 14px;
		cursor: pointer;
		text-align: left;
		width: 100%;
	}

	.option-icon {
		width: 44px;
		height: 44px;
		border-radius: 999px;
		display: flex;
		align-items: center;
		justify-content: center;
		flex-shrink: 0;
	}

	.option-icon.sage {
		background: rgba(143, 184, 168, 0.18);
	}

	.option-icon.peach {
		background: rgba(227, 160, 114, 0.18);
	}

	.option-text {
		flex: 1;
	}

	.option-title {
		font-size: 16px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	.option-subtitle {
		font-size: 13px;
		color: var(--color-text-secondary);
		margin-top: 2px;
	}
</style>
