<script lang="ts">
	import type { Snippet } from 'svelte';
	import Spinner from '#lib/components/Spinner.svelte';
	import { t } from '#lib/i18n/state.svelte.js';

	interface Props {
		onrefresh: () => Promise<void>;
		children: Snippet;
	}

	let { onrefresh, children }: Props = $props();

	// RESISTANCE rubber-bands the pull so it tracks the finger at half speed (a 1:1 pull feels
	// loose); ACTIVATION_PX is the dead zone the finger must clear before the pull takes the
	// gesture over from the browser; TRIGGER_PX is both the commit threshold and where the spinner
	// rests while the refetch runs; MAX_PULL_PX caps how far the content can be pushed down.
	const RESISTANCE = 2;
	const ACTIVATION_PX = 6;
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

	/** Whether every scroll container between `target` and the viewport is at its top.
	 *
	 *  `window.scrollY` alone answers this only while the viewport is the thing that scrolls, and
	 *  that is a property of the page's CSS, not of this component: an inner `overflow-y: auto`
	 *  pane, or a `body` turned into a scroll box (which is what `overflow-x: hidden` does to the
	 *  vertical axis — see global.css), both scroll with `window.scrollY` pinned at 0. Reading it
	 *  on its own would arm the pull at every scroll depth and `preventDefault()` the user's
	 *  scroll-up. Walking the ancestors instead keeps the check true wherever the page scrolls.
	 *
	 *  A container that cannot scroll reports `scrollTop === 0`, so no capability test is needed. */
	function atScrollTop(target: EventTarget | null): boolean {
		for (let node = target instanceof Element ? target : null; node; node = node.parentElement) {
			const { overflowY } = getComputedStyle(node);
			if ((overflowY === 'auto' || overflowY === 'scroll') && node.scrollTop > 0) return false;
		}
		// `<= 0` rather than `=== 0`: iOS reports a negative offset while rubber-banding past the top.
		return window.scrollY <= 0;
	}

	function handleTouchStart(event: TouchEvent): void {
		// Arm only at the very top of the document: anywhere else a downward drag is an ordinary
		// scroll and must be left entirely to the browser.
		if (refreshing || event.touches.length !== 1 || !atScrollTop(event.target)) return;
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

		// Dead zone. A downward drift of a pixel or two is the noise at the start of almost any
		// gesture, including a flick meant to scroll down, and `preventDefault()` on that first
		// move would cancel native scrolling for the whole touch — the browser offers that
		// decision once and never revisits it. Stay out of the way until the finger has committed.
		if (delta < ACTIVATION_PX) return;

		// Clearing the dead zone doesn't mean the gesture is still ours: the browser may have
		// claimed it as a scroll already, which it reports by marking the event uncancelable.
		// `preventDefault()` would be a no-op plus a console warning, so concede instead.
		if (!event.cancelable) {
			dragging = false;
			pullDistance = 0;
			return;
		}

		// Suppresses the browser's own overscroll for the duration of the pull. Only reachable
		// while armed and moving downward, so normal scrolling is never blocked. Requires the
		// non-passive listener registered in the effect below.
		event.preventDefault();
		// Measured from the activation point rather than the touch origin, so engaging the pull
		// doesn't snap the content down by the width of the dead zone.
		pullDistance = Math.min((delta - ACTIVATION_PX) / RESISTANCE, MAX_PULL_PX);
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
	class={['pull-indicator', { snapping: !dragging }]}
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
