<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import TextField from '#lib/components/TextField.svelte';
	import { requestLoginCode, verifyLoginCode } from '#lib/auth.js';
	import { postLoginPath } from '#lib/post-login.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Screen = 'form' | 'sent';

	// Which action is in flight, not just whether one is: every control is disabled while any of
	// them runs, but only the one the user pressed shows a spinner.
	type Pending = 'none' | 'request' | 'verify' | 'resend';

	let email = $state('');
	let code = $state('');
	let screen: Screen = $state('form');
	let pending: Pending = $state('none');
	let errorMessage: string = $state('');
	let noticeMessage: string = $state('');

	const busy = $derived(pending !== 'none');

	function describeError(err: unknown): string {
		return err instanceof Error ? err.message : String(err);
	}

	async function submit(event: SubmitEvent) {
		event.preventDefault();
		pending = 'request';
		errorMessage = '';

		try {
			await requestLoginCode(email);
			screen = 'sent';
		} catch (err) {
			// Stay on the email step: a failed send means no code exists to type, so advancing
			// would strand the user on a screen asking for something they'll never receive.
			errorMessage = describeError(err);
		} finally {
			pending = 'none';
		}
	}

	async function verify(event: SubmitEvent) {
		event.preventDefault();
		pending = 'verify';
		errorMessage = '';
		noticeMessage = '';

		try {
			const me = await verifyLoginCode(email, code);
			await goto(resolve(postLoginPath(me)));
		} catch (err) {
			// Stay on the code step so a mistyped code can simply be corrected.
			errorMessage = describeError(err);
		} finally {
			pending = 'none';
		}
	}

	async function resend() {
		pending = 'resend';
		errorMessage = '';
		noticeMessage = '';

		try {
			await requestLoginCode(email);
			// Issuing invalidates the previous code, so two codes now sit in the mailbox and only
			// the newer works. Say so, or the user reaches for the wrong one.
			code = '';
			noticeMessage = t().auth.checkEmail.resent;
		} catch (err) {
			errorMessage = describeError(err);
		} finally {
			pending = 'none';
		}
	}

	function useDifferentEmail() {
		email = '';
		code = '';
		errorMessage = '';
		noticeMessage = '';
		screen = 'form';
	}
</script>

<div class="screen">
	{#if screen === 'sent'}
		<form class="content" onsubmit={verify}>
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
			<div class="field-wrap">
				<TextField
					id="code"
					label={t().auth.checkEmail.codeLabel}
					type="text"
					placeholder={t().auth.checkEmail.codePlaceholder}
					required
					bind:value={code}
					disabled={busy}
					inputmode="numeric"
					autocomplete="one-time-code"
				/>
			</div>
			<Button type="submit" disabled={busy || !code} pending={pending === 'verify'}>
				{t().auth.checkEmail.submit}
			</Button>

			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			{#if noticeMessage}
				<p role="status" class="notice">{noticeMessage}</p>
			{/if}

			<div class="resend">
				<Button variant="text" onclick={resend} disabled={busy} pending={pending === 'resend'}>
					{t().auth.checkEmail.resend}
				</Button>
			</div>
			<Button variant="text-muted" onclick={useDifferentEmail}
				>{t().auth.checkEmail.useDifferentEmail}</Button
			>
		</form>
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
			<Button type="submit" disabled={busy || !email} pending={pending === 'request'}>
				{t().auth.signIn.submit}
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

	.notice {
		font-size: 13px;
		color: var(--color-text-secondary);
		text-align: center;
		margin: 0;
	}
</style>
