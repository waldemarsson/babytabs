<script lang="ts">
	import type { Snippet } from 'svelte';
	import Spinner from '$lib/components/Spinner.svelte';
	import { t } from '$lib/i18n/state.svelte';

	interface Props {
		onrefresh: () => Promise<void>;
		children: Snippet;
	}

	let { onrefresh, children }: Props = $props();

	// RESISTANCE rubber-bands the pull so it tracks the finger at half speed (a 1:1 pull feels
	// loose); TRIGGER_PX is both the commit threshold and where the spinner rests while the
	// refetch runs; MAX_PULL_PX caps how far the content can be pushed down.
	const RESISTANCE = 2;
	const TRIGGER_PX = 70;
	const MAX_PULL_PX = 90;

	let pullDistance = $state(0);
	let refreshing = $state(false);
	let dragging = $state(false);
	let startY = 0;

	const pastThreshold = $derived(pullDistance >= TRIGGER_PX);
	const visible = $derived(refreshing || pullDistance > 0);
	const statusText = $derived(
		refreshing
			? t().today.refresh.refreshing
			: pastThreshold
				? t().today.refresh.release
				: t().today.refresh.pull
	);

	function handleTouchStart(event: TouchEvent): void {
		// Arm only at the very top of the document: anywhere else a downward drag is an ordinary
		// scroll and must be left entirely to the browser.
		if (refreshing || event.touches.length !== 1 || window.scrollY > 0) return;
		dragging = true;
		startY = event.touches[0]?.clientY ?? 0;
	}

	function handleTouchMove(event: TouchEvent): void {
		if (!dragging) return;

		// A second finger landing mid-pull means a pinch, not a pull — disarm rather than
		// `preventDefault()` our way through it, which would block zooming at the top of the page.
		if (event.touches.length !== 1) {
			dragging = false;
			pullDistance = 0;
			return;
		}

		const delta = (event.touches[0]?.clientY ?? 0) - startY;
		if (delta <= 0) {
			// Upward movement — hand the gesture back so the page scrolls normally.
			dragging = false;
			pullDistance = 0;
			return;
		}

		// Suppresses the browser's own overscroll for the duration of the pull. Only reachable
		// while armed and moving downward, so normal scrolling is never blocked. Requires the
		// non-passive listener registered in the effect below.
		event.preventDefault();
		pullDistance = Math.min(delta / RESISTANCE, MAX_PULL_PX);
	}

	async function handleTouchEnd(): Promise<void> {
		if (!dragging) return;
		dragging = false;

		if (pullDistance < TRIGGER_PX) {
			pullDistance = 0;
			return;
		}

		refreshing = true;
		pullDistance = TRIGGER_PX;
		try {
			await onrefresh();
		} finally {
			refreshing = false;
			pullDistance = 0;
		}
	}

	$effect(() => {
		// Registered here rather than via `ontouchmove` attributes because `preventDefault()` only
		// takes effect on a non-passive listener, and Svelte's event attributes don't expose that
		// option. Listeners go on `window` so the gesture works anywhere on an unscrolled screen.
		const nonPassive = { passive: false };
		window.addEventListener('touchstart', handleTouchStart, nonPassive);
		window.addEventListener('touchmove', handleTouchMove, nonPassive);
		window.addEventListener('touchend', handleTouchEnd);
		window.addEventListener('touchcancel', handleTouchEnd);
		return () => {
			window.removeEventListener('touchstart', handleTouchStart);
			window.removeEventListener('touchmove', handleTouchMove);
			window.removeEventListener('touchend', handleTouchEnd);
			window.removeEventListener('touchcancel', handleTouchEnd);
		};
	});
</script>

<div
	class="pull-indicator"
	class:snapping={!dragging}
	style:height="{pullDistance}px"
	style:opacity={Math.min(pullDistance / TRIGGER_PX, 1)}
	aria-hidden="true"
>
	{#if visible}
		<Spinner size={18} color="var(--color-sage)" />
	{/if}
</div>

<!-- Always in the DOM, empty when idle: a live region added at the same moment its text appears
     is frequently missed by screen readers, so only the text may change, never the element. -->
<span class="sr-only" role="status">{visible ? statusText : ''}</span>

{@render children()}

<style>
	.pull-indicator {
		display: flex;
		align-items: center;
		justify-content: center;
		overflow: hidden;
	}

	/* Animate only once the finger is off — during the drag the height must track the touch
	   position exactly, and a transition there reads as lag. */
	.snapping {
		transition:
			height 0.2s ease,
			opacity 0.2s ease;
	}
</style>
