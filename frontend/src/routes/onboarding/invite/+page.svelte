<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import { getCurrentHousehold } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'error';

	let status: Status = $state('loading');
	let copied = $state(false);
	let inviteCode = $state('');
	let babyName = $state(t().onboarding.invite.defaultBabyName);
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
						if (household.babies.length === 0) {
							goto(resolve('/onboarding/baby'));
							return;
						}
						const newestBaby = household.babies[household.babies.length - 1];
						inviteCode = household.inviteCode;
						babyName = newestBaby?.name ?? t().onboarding.invite.defaultBabyName;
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
	const copyLabel = $derived(
		copied ? t().onboarding.invite.copied : t().onboarding.invite.copyCode
	);

	async function shareCode() {
		if (navigator.share) {
			try {
				await navigator.share({ title: t().onboarding.invite.shareTitle, text: inviteCode });
				return;
			} catch {
				// user cancelled the share sheet — fall through to clipboard
			}
		}
		await copyCode();
	}

	async function copyCode() {
		if (!inviteCode) return;
		await navigator.clipboard.writeText(inviteCode);
		copied = true;
		setTimeout(() => (copied = false), 1500);
	}

	function skip() {
		goto(resolve('/'));
	}
</script>

{#if status !== 'loading'}
	<div class="screen">
		<div class="content">
			<div class="copy">
				<h1>{t().onboarding.invite.title}</h1>
				<p>{t().onboarding.invite.subtitle(babyName)}</p>
			</div>

			<div class="code-card">
				<div class="code-label">{t().onboarding.invite.codeLabel}</div>
				<div class="code-value">{inviteCode}</div>
			</div>

			<Button onclick={shareCode}>{t().onboarding.invite.shareCode}</Button>
			<Button variant="text" onclick={copyCode}>{copyLabel}</Button>
			<Button variant="text-muted" onclick={skip}>{t().onboarding.invite.skip}</Button>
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
		margin: 0;
	}

	.code-card {
		background: var(--color-surface);
		border-radius: 24px;
		padding: 32px 20px;
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 10px;
	}

	.code-label {
		font-size: 12px;
		font-weight: 700;
		letter-spacing: 0.08em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	.code-value {
		font-size: 30px;
		font-weight: 800;
		letter-spacing: 0.08em;
		color: var(--color-sage);
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
