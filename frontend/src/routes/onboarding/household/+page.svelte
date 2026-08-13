<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import { createHousehold, getCurrentHousehold } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'creating' | 'error';

	let status: Status = $state('loading');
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
							status = 'ready';
							return;
						}

						goto(household.babies.length > 0 ? resolve('/') : resolve('/onboarding/baby'));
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

	async function chooseCreate() {
		status = 'creating';
		errorMessage = '';
		try {
			await createHousehold();
			goto(resolve('/onboarding/baby'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}

	function chooseJoin() {
		goto(resolve('/onboarding/join'));
	}
</script>

{#if status !== 'loading'}
	<div class="screen">
		<div class="content">
			<div class="copy">
				<h1>{t().onboarding.household.title}</h1>
				<p>{t().onboarding.household.subtitle}</p>
			</div>

			<button class="option-row" onclick={chooseCreate} disabled={status === 'creating'}>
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

			<button class="option-row" onclick={chooseJoin} disabled={status === 'creating'}>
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
			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
		</div>
	</div>
{/if}

<style>
	.content {
		display: flex;
		flex-direction: column;
		gap: 16px;
		padding: 24px 22px 40px;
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

	.option-row:disabled {
		opacity: 0.6;
		cursor: not-allowed;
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

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
