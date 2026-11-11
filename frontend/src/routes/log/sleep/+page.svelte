<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Button from '#lib/components/Button.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import SavedConfirmation from '#lib/components/SavedConfirmation.svelte';
	import MoonIcon from '#lib/components/icons/MoonIcon.svelte';
	import { editEvent, getToday } from '#lib/events.js';
	import { requireOnboardedBaby } from '#lib/guard.js';
	import type { HouseholdBaby } from '#lib/households.js';
	import { stopSleep } from '#lib/sleep.js';
	import {
		formatClockTime,
		formatDuration,
		formatElapsedSince,
		fromDatetimeLocalValue,
		toDatetimeLocalValue
	} from '#lib/format.js';
	import { isOnline } from '#lib/online.svelte.js';
	import { t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready';
	type SavedSleep = { durationMinutes: number; startedAt: string; endedAt: string };

	let status: Status = $state('loading');
	let now = $state(new Date());
	let baby: HouseholdBaby | null = $state(null);
	let activeSleepEventId = $state<string | null>(null);
	let activeSleepStartedAt = $state<string | null>(null);
	let saved: SavedSleep | null = $state(null);
	let stopPending = $state(false);
	let errorMessage = $state('');
	/** The start-time editor's `datetime-local` value, or null while the editor is closed. */
	let editingStart = $state<string | null>(null);
	let editStartPending = $state(false);

	$effect(() => {
		requireOnboardedBaby().then(async (result) => {
			if (!result) return;
			baby = result;

			try {
				const today = await getToday(result.id);
				if (today.lastSleep?.isActive) {
					activeSleepEventId = today.lastSleep.eventId;
					activeSleepStartedAt = today.lastSleep.startedAt;
				}
			} catch {
				goto(resolve('/login'));
				return;
			}

			if (!activeSleepStartedAt && !saved) {
				goto(resolve('/'));
				return;
			}
			status = 'ready';
		});
	});

	$effect(() => {
		const id = setInterval(() => (now = new Date()), 1000);
		return () => clearInterval(id);
	});

	const online = $derived(isOnline());
	const step = $derived(saved ? 'saved' : 'active');

	function openStartEditor() {
		if (!activeSleepStartedAt) return;
		errorMessage = '';
		editingStart = toDatetimeLocalValue(activeSleepStartedAt);
	}

	function closeStartEditor() {
		errorMessage = '';
		editingStart = null;
	}

	async function handleSaveStart() {
		if (!activeSleepEventId || !editingStart || editStartPending) return;
		const nextStart = fromDatetimeLocalValue(editingStart);
		// Mirrors the server's rule so the message can be translated; the server still enforces it.
		if (new Date(nextStart).getTime() > Date.now()) {
			errorMessage = t().log.sleep.startInFuture;
			return;
		}

		editStartPending = true;
		errorMessage = '';
		try {
			const updated = await editEvent(activeSleepEventId, { startTime: nextStart });
			activeSleepStartedAt = updated.startTime;
			editingStart = null;
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			editStartPending = false;
		}
	}

	async function handleStop() {
		if (!activeSleepEventId || stopPending || editingStart !== null) return;
		stopPending = true;
		errorMessage = '';
		try {
			const stopped = await stopSleep(activeSleepEventId);
			activeSleepEventId = null;
			activeSleepStartedAt = null;
			if (stopped.detail.kind !== 'sleep' || !stopped.endTime) return;

			saved = {
				durationMinutes: stopped.detail.durationMinutes,
				startedAt: stopped.startTime,
				endedAt: stopped.endTime
			};
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			stopPending = false;
		}
	}

	function handleBackToToday() {
		goto(resolve('/'));
	}

	$effect(() => {
		if (!saved) return;
		const id = setTimeout(handleBackToToday, 1000);
		return () => clearTimeout(id);
	});
</script>

{#if status === 'ready' && baby}
	<div class={['screen', { 'saved-screen': step === 'saved' }]}>
		{#if step === 'active' && activeSleepStartedAt}
			<PageHeader title={t().log.sleep.activeTitle(baby.name)} onback={handleBackToToday} />
			<div class="content">
				<div class="icon-outer">
					<div class="icon-inner">
						<MoonIcon size={30} color="var(--color-sage)" />
					</div>
				</div>
				<div class="text">
					<div class="subtitle">
						{t().log.sleep.startedAgo(formatElapsedSince(activeSleepStartedAt, now))}
					</div>
					{#if editingStart === null}
						<Button variant="text" disabled={!online || stopPending} onclick={openStartEditor}
							>{t().log.sleep.changeStart}</Button
						>
					{/if}
				</div>
				{#if editingStart !== null}
					<label class="field">
						<span class="label">{t().log.sleep.startTimeLabel}</span>
						<input
							type="datetime-local"
							bind:value={editingStart}
							max={toDatetimeLocalValue(now.toISOString())}
							disabled={editStartPending}
						/>
					</label>
					<div class="edit-actions">
						<Button variant="text" disabled={editStartPending} onclick={closeStartEditor}
							>{t().common.cancel}</Button
						>
						<Button
							variant="text"
							disabled={!online || !editingStart}
							pending={editStartPending}
							onclick={handleSaveStart}>{t().common.save}</Button
						>
					</div>
				{/if}
			</div>
			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}
			<Button
				disabled={!online || stopPending || editingStart !== null}
				pending={stopPending}
				onclick={handleStop}>{t().log.sleep.stop}</Button
			>
		{:else if step === 'saved' && saved}
			<SavedConfirmation
				accentColor="var(--color-sage)"
				tintBackground="rgba(143,184,168,0.18)"
				title={t().log.sleep.savedTitle}
				subtitle={t().log.sleep.saved(
					formatDuration(saved.durationMinutes * 60_000),
					formatClockTime(saved.startedAt),
					formatClockTime(saved.endedAt)
				)}
				onBackToToday={handleBackToToday}
			/>
		{/if}
	</div>
{/if}

<style>
	.screen {
		padding: 24px 22px 40px;
	}

	.screen:not(.saved-screen) {
		display: flex;
		flex-direction: column;
	}

	.screen.saved-screen {
		padding: 0;
	}

	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		align-items: center;
		justify-content: center;
		gap: 16px;
	}

	.icon-outer {
		width: 96px;
		height: 96px;
		border-radius: 999px;
		background: rgba(143, 184, 168, 0.14);
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.icon-inner {
		width: 64px;
		height: 64px;
		border-radius: 999px;
		background: rgba(143, 184, 168, 0.22);
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.text {
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 4px;
		text-align: center;
	}

	.subtitle {
		font-size: 15px;
		color: var(--color-text-secondary);
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 6px;
		align-self: stretch;
	}

	.label {
		font-size: 12.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.field input {
		background: var(--color-surface);
		border-radius: var(--radius-field);
		padding: 15px 16px;
		font-size: 15px;
		color: var(--color-text-primary);
		border: 1.5px solid transparent;
		width: 100%;
		max-width: 100%;
		min-width: 0;
		box-sizing: border-box;
		/* WebKit sizes date inputs from their intrinsic content and ignores the author width until
		   appearance is reset (same fix as the sleep edit screen). */
		-webkit-appearance: none;
		appearance: none;
	}

	.field input:focus {
		outline: none;
		border-color: var(--color-sage);
	}

	.edit-actions {
		display: flex;
		justify-content: flex-end;
		gap: 8px;
		align-self: stretch;
	}

	.error {
		margin: 0;
		font-size: 13px;
		color: var(--color-danger);
	}
</style>
