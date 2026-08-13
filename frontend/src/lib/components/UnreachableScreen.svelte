<script lang="ts">
	import Button from './Button.svelte';
	import OfflineIcon from './icons/OfflineIcon.svelte';
	import {
		canAutoReload,
		markAutoReload,
		probeServer,
		watchReachability
	} from '#lib/reachability.js';
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		/** Seam for tests. Recovery has to be a *full document reload*, never `goto()`: the usual
		 *  cause here is a route chunk whose dynamic import already failed, and the module registry
		 *  caches that rejection — a client-side navigation re-runs the same poisoned import and
		 *  fails identically. This is precisely why the app previously needed force-quitting. */
		reload?: () => void;
	}

	let { reload = () => location.reload() }: Props = $props();

	let probing = $state(false);

	async function retry() {
		if (probing) return;
		probing = true;
		// Probe before reloading so a still-dead server leaves the user on this screen with its
		// explanation, rather than reloading them into the same failure with no context.
		const reachable = await probeServer();
		probing = false;
		if (reachable) {
			reload();
		}
	}

	$effect(() =>
		watchReachability(() => {
			// The server is back, but "back" does not prove the original error is gone. Reloading
			// unconditionally would spin: error -> probe succeeds -> reload -> same error. Declining
			// (rather than stopping) keeps the watcher alive, so recovery resumes by itself once the
			// guard window passes instead of stranding the user on a screen with a working server.
			if (!canAutoReload()) {
				return false;
			}
			markAutoReload();
			reload();
			return true;
		})
	);
</script>

<div class="unreachable">
	<OfflineIcon size={28} />

	<h1>{t().errorPage.unreachable.title}</h1>
	<p>{t().errorPage.unreachable.body}</p>

	<div class="action">
		<Button onclick={retry} pending={probing}>
			{t().errorPage.unreachable.retry}
		</Button>
	</div>

	<!-- Only the in-flight state is announced. There is deliberately no "reconnected" message:
	     recovery reloads the document in the same tick, so any such text would never be on screen
	     long enough for anyone to read or hear. -->
	<p class="status" role="status">
		{#if probing}
			{t().errorPage.unreachable.retrying}
		{/if}
	</p>
</div>

<style>
	.unreachable {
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

	.action {
		width: 100%;
		max-width: 260px;
		margin-top: 6px;
	}

	.status {
		min-height: 1.2em;
		font-size: 13px;
		color: var(--color-text-tertiary);
	}
</style>
