<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '$lib/components/Button.svelte';
	import { getMe, needsOnboarding } from '$lib/auth';
	import { hasCompletedOnboarding, mock } from '$lib/mock/state.svelte';

	type Status = 'loading' | 'ready';

	let status: Status = $state('loading');
	let copyLabel = $state('Copy code');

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
				if (!hasCompletedOnboarding()) {
					goto(resolve('/onboarding/household'));
					return;
				}
				status = 'ready';
			})
			.catch(() => goto(resolve('/login')));
	});

	const babyName = $derived(mock.babies[mock.babies.length - 1]?.name ?? 'your baby');
	const inviteCode = $derived(mock.household?.inviteCode ?? '');

	async function shareCode() {
		if (navigator.share) {
			try {
				await navigator.share({ title: 'BabyTabs invite code', text: inviteCode });
				return;
			} catch {
				// user cancelled the share sheet — fall through to clipboard
			}
		}
		await copyCode();
	}

	async function copyCode() {
		await navigator.clipboard.writeText(inviteCode);
		copyLabel = 'Copied!';
		setTimeout(() => (copyLabel = 'Copy code'), 1500);
	}

	function skip() {
		goto(resolve('/'));
	}
</script>

{#if status === 'ready'}
	<div class="screen">
		<div class="content">
			<div class="copy">
				<h1>Invite your partner</h1>
				<p>Share this code so they can join {babyName}'s timeline.</p>
			</div>

			<div class="code-card">
				<div class="code-label">Invite code</div>
				<div class="code-value">{inviteCode}</div>
			</div>

			<Button onclick={shareCode}>Share code</Button>
			<Button variant="text" onclick={copyCode}>{copyLabel}</Button>
			<Button variant="text-muted" onclick={skip}>Skip for now</Button>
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
</style>
