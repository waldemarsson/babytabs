<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from './Button.svelte';
	import UnreachableScreen from './UnreachableScreen.svelte';
	import { probeServer } from '#lib/reachability.js';
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		/** `page.status` at the boundary. */
		status: number;
		/** `page.error.message` — the real one, preserved by `hooks.client.ts`. */
		message: string;
		/** `page.error.kind` — an opening guess only; see below. */
		kind: 'unreachable' | 'generic';
		/** Test seam — see the note in `UnreachableScreen.svelte` on why recovery reloads the
		 *  document instead of navigating. */
		reload?: () => void;
	}

	let { status, message, kind, reload = () => location.reload() }: Props = $props();

	// Everything `+error.svelte` would otherwise own lives here instead: a SvelteKit route
	// component may not take custom props, and without a seam for `reload` none of this could be
	// tested. `+error.svelte` is left as a pure adapter over `page`.

	// `handleError` (src/hooks.client.ts) classifies by error wording, which differs per engine and
	// will drift. So it is only the opening guess: a probe runs on mount and the *server's* answer
	// decides, in both directions — a "generic" error whose probe fails is really an outage, and an
	// "unreachable" guess whose probe succeeds is really a bug whose detail the user should see.
	// Worst case a wrong guess costs one frame of the wrong screen, never a wrong outcome.
	let probedUnreachable = $state<boolean | null>(null);

	const unreachable = $derived(probedUnreachable ?? kind === 'unreachable');

	$effect(() => {
		let cancelled = false;
		void probeServer().then((reachable) => {
			if (!cancelled) probedUnreachable = !reachable;
		});
		return () => (cancelled = true);
	});
</script>

{#if unreachable}
	<UnreachableScreen {reload} />
{:else}
	<div class="error">
		<h1>{t().errorPage.generic.title}</h1>
		<p>{t().errorPage.generic.body}</p>

		<!-- The status and raw message, verbatim. This is the app's only window into what actually
		     failed (nothing here is logged anywhere), so it stays visible rather than tucked away. -->
		<p class="detail">
			{t().errorPage.generic.detail(status, message || t().errorPage.generic.unknownError)}
		</p>

		<div class="actions">
			<Button onclick={reload}>{t().errorPage.generic.retry}</Button>
			<Button variant="text" onclick={() => goto(resolve('/'))}>
				{t().errorPage.generic.backToToday}
			</Button>
		</div>
	</div>
{/if}

<style>
	.error {
		min-height: 100dvh;
		display: flex;
		flex-direction: column;
		align-items: center;
		justify-content: center;
		text-align: center;
		gap: 14px;
		padding: 32px 28px;
		background: var(--color-bg);
	}

	h1 {
		margin: 0;
		font-size: 19px;
		font-weight: 700;
		color: var(--color-text-primary);
	}

	p {
		margin: 0;
		max-width: 30ch;
		font-size: 14px;
		line-height: 1.5;
		color: var(--color-text-secondary);
	}

	.detail {
		font-family: ui-monospace, monospace;
		font-size: 12px;
		color: var(--color-text-tertiary);
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 10px 14px;
		max-width: 100%;
		/* Chunk-import failures carry a full URL; let it wrap rather than widen the page. */
		overflow-wrap: anywhere;
	}

	.actions {
		width: 100%;
		max-width: 260px;
		margin-top: 6px;
		display: flex;
		flex-direction: column;
		gap: 12px;
	}
</style>
