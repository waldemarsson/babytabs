<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '$lib/components/Avatar.svelte';
	import BackButton from '$lib/components/BackButton.svelte';
	import Button from '$lib/components/Button.svelte';
	import TextField from '$lib/components/TextField.svelte';
	import { getMe, logout, updateMe } from '$lib/auth';
	import { requireOnboardedUser } from '$lib/guard';
	import {
		getAvailableLocales,
		getLocale,
		setLocale,
		t,
		type Locale
	} from '$lib/i18n/state.svelte';

	type Status = 'loading' | 'ready' | 'saving' | 'error';

	const languageOptions = getAvailableLocales();
	const timezoneOptions = Intl.supportedValuesOf('timeZone');

	let status: Status = $state('loading');
	let name = $state('');
	let email = $state('');
	let language: Locale = $state(getLocale());
	let timezone = $state('UTC');
	let errorMessage = $state('');

	function isRegisteredLocale(value: string): value is Locale {
		return (languageOptions as string[]).includes(value);
	}

	$effect(() => {
		requireOnboardedUser()
			.then(async (result) => {
				if (!result) return;
				const me = await getMe();
				if (!me) {
					goto(resolve('/login'));
					return;
				}
				name = me.name ?? '';
				email = me.email;
				language = isRegisteredLocale(me.language) ? me.language : getLocale();
				timezone = timezoneOptions.includes(me.timezone) ? me.timezone : 'UTC';
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	async function submit(event: SubmitEvent): Promise<void> {
		event.preventDefault();
		if (!name.trim()) return;
		status = 'saving';
		errorMessage = '';
		try {
			await updateMe(name.trim(), language, timezone);
			// Applies the just-saved language to this session's locale immediately, rather than
			// waiting for a reload — the server value is the signed-in source of truth either way.
			setLocale(language);
			status = 'ready';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}

	async function handleLogout(): Promise<void> {
		await logout();
		goto(resolve('/login'));
	}

	function goBack(): void {
		goto(resolve('/settings'));
	}
</script>

{#if status !== 'loading'}
	<div class="screen">
		<form class="content" onsubmit={submit}>
			<BackButton onclick={goBack} />
			<h1>{t().settings.account.title}</h1>

			<Avatar initial={name[0]?.toUpperCase() ?? '?'} size={56} fontSize={20} />

			<TextField
				id="account-name"
				label={t().settings.account.nameLabel}
				bind:value={name}
				required
				disabled={status === 'saving'}
				autocomplete="given-name"
			/>

			<div class="field">
				<span class="field-label">{t().settings.account.emailLabel}</span>
				<div class="readonly-row">
					<span class="readonly-value">{email}</span>
					<span class="verified-tag">{t().settings.account.verified}</span>
				</div>
			</div>

			<div class="field">
				<label class="field-label" for="account-language"
					>{t().settings.account.languageLabel}</label
				>
				<select
					id="account-language"
					class="select-row"
					bind:value={language}
					disabled={status === 'saving'}
				>
					{#each languageOptions as option (option)}
						<option value={option}>{option}</option>
					{/each}
				</select>
			</div>

			<div class="field">
				<label class="field-label" for="account-timezone"
					>{t().settings.account.timezoneLabel}</label
				>
				<select
					id="account-timezone"
					class="select-row"
					bind:value={timezone}
					disabled={status === 'saving'}
				>
					{#each timezoneOptions as option (option)}
						<option value={option}>{option}</option>
					{/each}
				</select>
			</div>

			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}

			<Button
				type="submit"
				disabled={status === 'saving' || !name.trim()}
				pending={status === 'saving'}
			>
				{t().settings.account.saveChanges}
			</Button>

			<Button variant="danger" type="button" onclick={handleLogout}>
				{t().settings.account.logOut}
			</Button>
		</form>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 16px;
		padding: 60px 20px 40px;
	}

	h1 {
		align-self: flex-start;
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin: 0;
	}

	.field {
		width: 100%;
		display: flex;
		flex-direction: column;
		gap: 6px;
	}

	.field-label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.readonly-row {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 15px 16px;
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 10px;
	}

	.readonly-value {
		font-size: 15px;
		color: var(--color-text-secondary);
	}

	.verified-tag {
		font-size: 11px;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--color-sage);
		background: var(--color-sage-tint-bg);
		border: 1px solid var(--color-sage-tint-border);
		border-radius: var(--radius-pill);
		padding: 3px 8px;
		flex-shrink: 0;
	}

	.select-row {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 15px 16px;
		font-size: 15px;
		color: var(--color-text-primary);
		border: 1.5px solid transparent;
		width: 100%;
		appearance: none;
		-webkit-appearance: none;
		background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='10' height='6' viewBox='0 0 10 6'%3E%3Cpath d='M1 1l4 4 4-4' stroke='%23787d82' stroke-width='1.5' fill='none' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E");
		background-repeat: no-repeat;
		background-position: right 16px center;
	}

	.select-row:focus {
		outline: none;
		border-color: var(--color-sage);
	}

	.select-row:disabled {
		opacity: 0.6;
	}

	.error {
		width: 100%;
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
