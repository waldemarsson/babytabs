<script lang="ts">
	import Button from '$lib/components/Button.svelte';
	import TextField from '$lib/components/TextField.svelte';
	import { requestMagicLink } from '$lib/auth';
	import { t } from '$lib/i18n/state.svelte';

	type Screen = 'form' | 'sent';

	let email = $state('');
	let screen: Screen = $state('form');
	let busy = $state(false);
	let magicLink: string = $state('');
	let errorMessage: string = $state('');

	async function submit(event: SubmitEvent) {
		event.preventDefault();
		busy = true;
		errorMessage = '';

		try {
			const result = await requestMagicLink(email);
			magicLink = result.magicLink;
			screen = 'sent';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			busy = false;
		}
	}

	async function resend() {
		busy = true;
		errorMessage = '';

		try {
			const result = await requestMagicLink(email);
			magicLink = result.magicLink;
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			busy = false;
		}
	}

	function useDifferentEmail() {
		email = '';
		magicLink = '';
		errorMessage = '';
		screen = 'form';
	}
</script>

<div class="screen">
	{#if screen === 'sent'}
		<div class="content">
			<div class="icon-circle">
				<svg width="32" height="32" viewBox="0 0 32 32">
					<rect
						x="3"
						y="7"
						width="26"
						height="18"
						rx="4"
						fill="none"
						stroke="var(--color-sage)"
						stroke-width="2"
					/>
					<path
						d="M4 9l12 9 12-9"
						fill="none"
						stroke="var(--color-sage)"
						stroke-width="2"
						stroke-linecap="round"
						stroke-linejoin="round"
					/>
				</svg>
			</div>
			<div class="copy">
				<h1>{t().auth.checkEmail.title}</h1>
				<p>
					{t().auth.checkEmail.bodyBefore}<span class="emphasis">{email}</span>{t().auth.checkEmail
						.bodyAfter}
				</p>
			</div>
			<div class="resend">
				<Button variant="text" onclick={resend} disabled={busy}>
					{busy ? t().auth.checkEmail.resending : t().auth.checkEmail.resend}
				</Button>
			</div>
			<Button variant="text-muted" onclick={useDifferentEmail}
				>{t().auth.checkEmail.useDifferentEmail}</Button
			>

			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}

			{#if magicLink}
				<!-- MVP-only: magic links are shown here instead of emailed until sending is wired up. -->
				<p class="dev-link">
					{t().auth.checkEmail.devNoticePrefix}
					<a href={magicLink} rel="external">{magicLink}</a>
				</p>
			{/if}
		</div>
	{:else}
		<form class="content" onsubmit={submit}>
			<img src="/icon.png" alt={t().auth.signIn.iconAlt} class="app-icon" />
			<div class="copy">
				<h1>{t().auth.signIn.title}</h1>
				<p>{t().auth.signIn.subtitle}</p>
			</div>
			<div class="field-wrap">
				<TextField
					id="email"
					label={t().auth.signIn.emailLabel}
					type="email"
					placeholder={t().auth.signIn.emailPlaceholder}
					required
					bind:value={email}
					disabled={busy}
					autocomplete="email"
				/>
			</div>
			<Button type="submit" disabled={busy || !email}>
				{busy ? t().auth.signIn.submitting : t().auth.signIn.submit}
			</Button>
			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
		</form>
	{/if}
</div>

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		align-items: center;
		justify-content: center;
		gap: 20px;
		padding: 0 28px;
	}

	.app-icon {
		width: 72px;
		height: 72px;
	}

	.icon-circle {
		width: 72px;
		height: 72px;
		border-radius: 24px;
		background: var(--color-surface-alt);
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.copy {
		text-align: center;
	}

	.copy h1 {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin: 0 0 8px;
	}

	.copy p {
		font-size: 14.5px;
		line-height: 1.5;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.emphasis {
		color: #d7d5d0;
	}

	.field-wrap {
		width: 100%;
		margin-top: 8px;
	}

	.resend {
		margin-top: 4px;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		text-align: center;
		margin: 0;
	}

	.dev-link {
		font-size: 12px;
		color: var(--color-text-tertiary);
		text-align: center;
		word-break: break-all;
		margin-top: 8px;
	}

	.dev-link a {
		color: var(--color-text-secondary);
	}
</style>
