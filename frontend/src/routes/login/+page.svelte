<script lang="ts">
	import { requestMagicLink } from '$lib/auth';

	type Status = 'idle' | 'sending' | 'sent' | 'error';

	let email = $state('');
	let status: Status = $state('idle');
	let magicLink: string = $state('');
	let errorMessage: string = $state('');

	async function submit(event: SubmitEvent) {
		event.preventDefault();
		status = 'sending';
		errorMessage = '';

		try {
			const result = await requestMagicLink(email);
			magicLink = result.magicLink;
			status = 'sent';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}
</script>

<h1>Log in / sign up</h1>

<p>Enter your email — no password needed, we'll give you a one-time login link.</p>

<form onsubmit={submit}>
	<label for="email">Email</label>
	<input id="email" type="email" required bind:value={email} disabled={status === 'sending'} />
	<button type="submit" disabled={status === 'sending' || !email}>
		{status === 'sending' ? 'Sending…' : 'Send magic link'}
	</button>
</form>

{#if status === 'error'}
	<p role="alert">{errorMessage}</p>
{/if}

{#if status === 'sent'}
	<!-- MVP-only: the real flow will email this link instead of displaying it here. -->
	<p>
		Magic link (dev mode — this will be emailed to you later):
		<br />
		<a href={magicLink}>{magicLink}</a>
	</p>
{/if}
