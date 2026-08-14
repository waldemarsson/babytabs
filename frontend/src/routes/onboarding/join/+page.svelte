<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import { getMe, needsOnboarding } from '#lib/auth.js';
	import { getCurrentHousehold, joinHousehold } from '#lib/households.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'joining' | 'error';

	const LENGTH = 8;

	let status: Status = $state('loading');
	let chars: string[] = $state(Array(LENGTH).fill(''));
	let inputs: (HTMLInputElement | null)[] = [];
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

	const code = $derived(`${chars.slice(0, 4).join('')}-${chars.slice(4).join('')}`);
	const complete = $derived(chars.every((c) => c.length === 1));

	function handleInput(index: number, event: Event) {
		const target = event.target as HTMLInputElement;
		const value = target.value.toUpperCase().slice(-1);
		chars[index] = value;
		if (value && index < LENGTH - 1) {
			inputs[index + 1]?.focus();
		}
	}

	function handleKeydown(index: number, event: KeyboardEvent) {
		if (event.key === 'Backspace' && !chars[index] && index > 0) {
			inputs[index - 1]?.focus();
		}
	}

	function handlePaste(event: ClipboardEvent) {
		const text = event.clipboardData?.getData('text') ?? '';
		const pasted = text
			.toUpperCase()
			.replace(/[^A-Z0-9]/g, '')
			.slice(0, LENGTH);
		if (!pasted) return;
		event.preventDefault();
		chars = Array.from({ length: LENGTH }, (_, i) => pasted[i] ?? '');
		inputs[Math.min(pasted.length, LENGTH - 1)]?.focus();
	}

	async function submit(event: SubmitEvent) {
		event.preventDefault();
		if (!complete) return;
		status = 'joining';
		errorMessage = '';

		try {
			const household = await joinHousehold(code);
			goto(household.babies.length > 0 ? resolve('/') : resolve('/onboarding/baby'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			status = 'error';
		}
	}
</script>

{#if status !== 'loading'}
	<div class="screen">
		<form class="content" onsubmit={submit}>
			<div class="copy">
				<h1>{t().onboarding.join.title}</h1>
				<p>{t().onboarding.join.subtitle}</p>
			</div>

			<div class="code-boxes">
				{#each chars as char, i (i)}
					{#if i === 4}
						<span class="separator">-</span>
					{/if}
					<input
						bind:this={inputs[i]}
						class="code-box"
						type="text"
						inputmode="text"
						maxlength="1"
						value={char}
						oninput={(e) => handleInput(i, e)}
						onkeydown={(e) => handleKeydown(i, e)}
						onpaste={handlePaste}
						disabled={status === 'joining'}
					/>
				{/each}
			</div>

			{#if status === 'error'}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}

			<div class="spacer"></div>
			<Button
				type="submit"
				disabled={!complete || status === 'joining'}
				pending={status === 'joining'}
			>
				{t().onboarding.join.submit}
			</Button>
		</form>
	</div>
{/if}

<style>
	.content {
		flex: 1;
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

	.code-boxes {
		display: flex;
		gap: 8px;
		justify-content: center;
		margin: 8px 0;
		flex-wrap: wrap;
	}

	.code-box {
		width: 38px;
		height: 46px;
		border-radius: 12px;
		background: var(--color-surface);
		border: 1.5px solid transparent;
		text-align: center;
		font-size: 18px;
		font-weight: 700;
		color: var(--color-text-primary);
		text-transform: uppercase;
	}

	.code-box:focus {
		outline: none;
		background: var(--color-surface-alt);
		border-color: var(--color-sage);
	}

	.spacer {
		flex: 1;
	}

	.separator {
		display: inline-flex;
		align-items: center;
		color: var(--color-text-tertiary);
		font-weight: 700;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
