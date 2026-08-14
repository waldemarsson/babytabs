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

/** Records live browser connectivity. Wired from the root layout's `<svelte:window bind:online>`,
 *  which seeds it from `navigator.onLine` on mount and updates it on every `online`/`offline`
 *  event — so nothing here registers a listener of its own. */
export function setOnline(value: boolean): void {
	network.online = value;
}
