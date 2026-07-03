// Shared reactive online/offline flag — extracted from Today's +page.svelte since sleep-active
// and breastfeed-active/side screens also need to disable timer-start/stop actions while offline
// (see docs/quick-action-flows-progress.md, task 10). Not persisted: it reflects live browser
// connectivity, not stored state.
const network = $state({ online: true });

/** Reads the current online/offline flag. Call fresh at each use site (e.g. inside `$derived`)
 *  so reads stay reactive, same convention as `t()` in i18n/state.svelte.ts. */
export function isOnline(): boolean {
	return network.online;
}

/** Wires the `online`/`offline` window listeners once, from the root layout. Call inside an
 *  `$effect` so the listeners are registered/cleaned up with the component lifecycle. */
export function initOnlineTracking(): () => void {
	network.online = navigator.onLine;
	const goOnline = () => (network.online = true);
	const goOffline = () => (network.online = false);
	window.addEventListener('online', goOnline);
	window.addEventListener('offline', goOffline);
	return () => {
		window.removeEventListener('online', goOnline);
		window.removeEventListener('offline', goOffline);
	};
}
