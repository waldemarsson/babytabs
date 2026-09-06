<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import Avatar from '#lib/components/Avatar.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Button from '#lib/components/Button.svelte';
	import Toggle from '#lib/components/Toggle.svelte';
	import { getMe } from '#lib/auth.js';
	import { requireOnboardedUser } from '#lib/guard.js';
	import {
		deleteHousehold,
		getCurrentHousehold,
		leaveHousehold,
		removeMember,
		rotateInviteCode,
		saveHouseholdPreferences,
		type HouseholdPreferences,
		type HouseholdResponse
	} from '#lib/households.js';
	import { getLocaleTag, t } from '#lib/i18n/state.svelte.js';

	type Status = 'loading' | 'ready' | 'error';
	type ConfirmTarget = { kind: 'leave' } | { kind: 'delete' } | { kind: 'remove'; userId: string };

	let status: Status = $state('loading');
	let household = $state<HouseholdResponse | null>(null);
	let myUserId = $state('');
	let errorMessage = $state('');
	let copied = $state(false);
	let rotatePending = $state(false);
	let leavePending = $state(false);
	let deletePending = $state(false);
	let removePendingUserId = $state<string | null>(null);
	let confirming = $state<ConfirmTarget | null>(null);

	$effect(() => {
		requireOnboardedUser()
			.then(async (result) => {
				if (!result) return;
				const [me, current] = await Promise.all([getMe(), getCurrentHousehold()]);
				if (!me || !current) {
					goto(resolve('/login'));
					return;
				}
				myUserId = me.id;
				household = current;
				status = 'ready';
			})
			.catch((err) => {
				errorMessage = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});

	const isAdmin = $derived(household?.members.find((m) => m.userId === myUserId)?.isAdmin ?? false);
	const isSoleMember = $derived(household?.members.length === 1);
	const canDelete = $derived(isAdmin && isSoleMember);

	// Preferences are edited optimistically: the switch flips at once (a control that lags a round
	// trip feels broken) and the previous set is restored if the save fails, so the UI never shows a
	// state the server rejected. Open to every member, not just admins — this configures the shared
	// home screen, not the household's structure.
	const preferences = $derived(household?.preferences ?? null);
	let preferencesError = $state('');
	let preferencesPending = $state(false);

	const warningHours = Array.from({ length: 24 }, (_, hour) => hour);

	async function applyPreferences(change: Partial<HouseholdPreferences>): Promise<void> {
		if (!household || preferencesPending) return;
		const previous = household.preferences;
		const next = { ...previous, ...change };

		household = { ...household, preferences: next };
		preferencesError = '';
		preferencesPending = true;
		try {
			household = await saveHouseholdPreferences(next);
		} catch {
			// Deliberately not the server's message: a failed toggle needs to say "your tap didn't
			// stick", and the reverted switch beside it is most of that sentence already.
			//
			// Re-checked rather than relying on the narrowing above: a concurrent `refresh()` (from
			// removing a member) can null `household` while the save is in flight, and spreading null
			// would fabricate an empty household that types fine and renders as garbage.
			if (household) household = { ...household, preferences: previous };
			preferencesError = t().settings.household.tracking.saveError;
		} finally {
			preferencesPending = false;
		}
	}

	function formatJoined(iso: string): string {
		return new Date(iso).toLocaleDateString(getLocaleTag(), {
			month: 'short',
			day: 'numeric',
			year: 'numeric'
		});
	}

	async function refresh(): Promise<void> {
		household = await getCurrentHousehold();
	}

	async function shareCode(): Promise<void> {
		if (!household) return;
		if (navigator.share) {
			try {
				await navigator.share({
					title: t().onboarding.invite.shareTitle,
					text: household.inviteCode
				});
				return;
			} catch {
				// user cancelled the share sheet — fall through to clipboard
			}
		}
		await copyCode();
	}

	async function copyCode(): Promise<void> {
		if (!household) return;
		await navigator.clipboard.writeText(household.inviteCode);
		copied = true;
		setTimeout(() => (copied = false), 1500);
	}

	async function handleRotate(): Promise<void> {
		rotatePending = true;
		errorMessage = '';
		try {
			const inviteCode = await rotateInviteCode();
			if (household) household = { ...household, inviteCode };
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			rotatePending = false;
		}
	}

	function cancelConfirm(): void {
		confirming = null;
	}

	async function confirmRemove(userId: string): Promise<void> {
		removePendingUserId = userId;
		errorMessage = '';
		try {
			await removeMember(userId);
			confirming = null;
			await refresh();
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
		} finally {
			removePendingUserId = null;
		}
	}

	async function confirmLeave(): Promise<void> {
		leavePending = true;
		errorMessage = '';
		try {
			await leaveHousehold();
			goto(resolve('/onboarding/household'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			leavePending = false;
			confirming = null;
		}
	}

	async function confirmDelete(): Promise<void> {
		deletePending = true;
		errorMessage = '';
		try {
			await deleteHousehold();
			goto(resolve('/onboarding/household'));
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : String(err);
			deletePending = false;
			confirming = null;
		}
	}

	function goBack(): void {
		goto(resolve('/settings'));
	}
</script>

{#if status === 'ready' && household}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().settings.household.title} onback={goBack} />

			<div class="member-list">
				{#each household.members as member (member.userId)}
					<div class="member-row">
						<Avatar initial={member.name?.[0]?.toUpperCase() ?? '?'} size={40} />
						<div class="member-text">
							<div class="member-name">
								{member.name ?? member.userId}
								{#if member.userId === myUserId}
									<span class="you-tag">{t().settings.household.you}</span>
								{/if}
							</div>
							<div class="member-joined">
								{t().settings.household.joined(formatJoined(member.joinedAt))}
							</div>
						</div>
						{#if member.isAdmin}
							<span class="admin-pill">{t().settings.household.admin}</span>
						{:else if isAdmin}
							{#if confirming?.kind === 'remove' && confirming.userId === member.userId}
								<div class="inline-confirm-wrap">
									<p class="confirm-prompt">
										{t().settings.household.removeConfirmPrompt(member.name ?? member.userId)}
									</p>
									<div class="inline-confirm">
										<button type="button" class="confirm-cancel" onclick={cancelConfirm}>
											{t().common.cancel}
										</button>
										<Button
											variant="danger"
											fullWidth={false}
											disabled={removePendingUserId === member.userId}
											pending={removePendingUserId === member.userId}
											onclick={() => confirmRemove(member.userId)}
										>
											{t().settings.household.remove}
										</Button>
									</div>
								</div>
							{:else}
								<Button
									variant="danger"
									fullWidth={false}
									onclick={() => (confirming = { kind: 'remove', userId: member.userId })}
								>
									{t().settings.household.remove}
								</Button>
							{/if}
						{/if}
					</div>
				{/each}
			</div>

			<div class="invite-card">
				<div class="invite-label">{t().settings.household.inviteCodeLabel}</div>
				<div class="invite-code">{household.inviteCode}</div>
				<div class="invite-actions">
					<Button onclick={shareCode} fullWidth={false}>{t().onboarding.invite.shareCode}</Button>
					<Button variant="text" onclick={copyCode}>
						{copied ? t().onboarding.invite.copied : t().onboarding.invite.copyCode}
					</Button>
					<Button
						variant="text"
						onclick={handleRotate}
						disabled={!isAdmin || rotatePending}
						pending={rotatePending}
					>
						{t().settings.household.rotateCode}
					</Button>
				</div>
			</div>

			{#if errorMessage}
				<p role="alert" class="error">{errorMessage}</p>
			{/if}

			{#if preferences}
				<section class="tracking">
					<h2>{t().settings.household.tracking.heading}</h2>
					<p class="section-subtitle">{t().settings.household.tracking.subtitle}</p>

					<div class="nav-card">
						<Toggle
							label={t().settings.household.tracking.sleep}
							checked={preferences.trackSleep}
							disabled={preferencesPending}
							onchange={(trackSleep) => applyPreferences({ trackSleep })}
						/>
						<Toggle
							label={t().settings.household.tracking.feed}
							checked={preferences.trackFeed}
							disabled={preferencesPending}
							onchange={(trackFeed) => applyPreferences({ trackFeed })}
						/>
						<Toggle
							label={t().settings.household.tracking.diaper}
							checked={preferences.trackDiaper}
							disabled={preferencesPending}
							onchange={(trackDiaper) => applyPreferences({ trackDiaper })}
						/>
						<Toggle
							label={t().settings.household.tracking.vitaminD}
							checked={preferences.trackVitaminD}
							disabled={preferencesPending}
							onchange={(trackVitaminD) => applyPreferences({ trackVitaminD })}
						/>
						<!-- Unlike the four above, this one gates a reference surface rather than a
						     logging one — turning it off hides the Today block and the development
						     screen, and keeps every leap mark already recorded. -->
						<Toggle
							label={t().settings.household.tracking.development}
							hint={t().settings.household.tracking.developmentHint}
							checked={preferences.trackDevelopment}
							disabled={preferencesPending}
							onchange={(trackDevelopment) => applyPreferences({ trackDevelopment })}
						/>
					</div>

					<!-- Turning everything off is allowed; say what it leaves behind rather than
					     blocking it. -->
					{#if !preferences.trackSleep && !preferences.trackFeed && !preferences.trackDiaper && !preferences.trackVitaminD}
						<p class="helper">{t().settings.household.tracking.nothingTracked}</p>
					{/if}

					<h2 class="subheading">{t().settings.household.tracking.warningHeading}</h2>
					<div class="nav-card">
						<!-- Disabled rather than hidden while vitamin D is off: the reminder's dependency
						     on the toggle above is only visible if the control stays on screen. -->
						<Toggle
							label={t().settings.household.tracking.warningEnabled}
							hint={preferences.trackVitaminD
								? undefined
								: t().settings.household.tracking.warningDisabledHint}
							checked={preferences.vitaminDWarningEnabled}
							disabled={preferencesPending || !preferences.trackVitaminD}
							onchange={(vitaminDWarningEnabled) => applyPreferences({ vitaminDWarningEnabled })}
						/>
						<div class="hour-row">
							<label class="hour-label" for="vitamin-d-warning-hour">
								{t().settings.household.tracking.warningHourLabel}
							</label>
							<select
								id="vitamin-d-warning-hour"
								class="hour-select"
								value={preferences.vitaminDWarningHour}
								disabled={preferencesPending ||
									!preferences.trackVitaminD ||
									!preferences.vitaminDWarningEnabled}
								onchange={(event) =>
									applyPreferences({
										vitaminDWarningHour: Number(event.currentTarget.value)
									})}
							>
								{#each warningHours as hour (hour)}
									<option value={hour}>
										{t().settings.household.tracking.warningHourOption(hour)}
									</option>
								{/each}
							</select>
						</div>
					</div>

					{#if preferencesError}
						<p role="alert" class="error">{preferencesError}</p>
					{/if}
				</section>
			{/if}

			<div class="danger-zone">
				{#if confirming?.kind === 'leave'}
					<div class="inline-confirm-wrap">
						<p class="confirm-prompt">{t().settings.household.leaveConfirmPrompt}</p>
						<div class="inline-confirm full">
							<button type="button" class="confirm-cancel" onclick={cancelConfirm}>
								{t().common.cancel}
							</button>
							<Button variant="danger" pending={leavePending} onclick={confirmLeave}>
								{t().settings.household.leaveHousehold}
							</Button>
						</div>
					</div>
				{:else}
					<Button
						variant="danger"
						disabled={isSoleMember}
						onclick={() => (confirming = { kind: 'leave' })}
					>
						{t().settings.household.leaveHousehold}
					</Button>
					{#if isSoleMember}
						<p class="helper">{t().settings.household.leaveSoleMemberHelper}</p>
					{/if}
				{/if}

				{#if confirming?.kind === 'delete'}
					<div class="inline-confirm-wrap">
						<p class="confirm-prompt">{t().settings.household.deleteConfirmPrompt}</p>
						<div class="inline-confirm full">
							<button type="button" class="confirm-cancel" onclick={cancelConfirm}>
								{t().common.cancel}
							</button>
							<Button variant="danger" pending={deletePending} onclick={confirmDelete}>
								{t().settings.household.deleteHousehold}
							</Button>
						</div>
					</div>
				{:else}
					<Button
						variant="danger"
						disabled={!canDelete}
						onclick={() => (confirming = { kind: 'delete' })}
					>
						{t().settings.household.deleteHousehold}
					</Button>
					{#if !canDelete}
						<p class="helper">{t().settings.household.deleteHelper}</p>
					{/if}
				{/if}
			</div>
		</div>
	</div>
{:else if status === 'error'}
	<div class="screen">
		<div class="content">
			<PageHeader title={t().settings.household.title} onback={goBack} />
			<p role="alert" class="error">{errorMessage}</p>
		</div>
	</div>
{/if}

<style>
	.content {
		flex: 1;
		display: flex;
		flex-direction: column;
		gap: 18px;
		padding: 24px 20px 40px;
	}

	.member-list {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		display: flex;
		flex-direction: column;
	}

	.tracking {
		display: flex;
		flex-direction: column;
		gap: 10px;
	}

	.tracking h2 {
		font-size: 15px;
		font-weight: 700;
		color: var(--color-text-primary);
		margin: 0;
	}

	.tracking .subheading {
		margin-top: 10px;
	}

	.section-subtitle {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.nav-card {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		overflow: hidden;
		display: flex;
		flex-direction: column;
	}

	/* No border-top: the Toggle above already draws its own bottom divider (it is not the card's
	   last child), and adding one here stacks two 1px rules into a visible double line. */
	.hour-row {
		display: flex;
		align-items: center;
		gap: 14px;
		padding: 16px 20px;
	}

	.hour-label {
		flex: 1;
		font-size: 15px;
		font-weight: 600;
		color: var(--color-text-primary);
	}

	.hour-select {
		font-size: 15px;
		font-weight: 600;
		color: var(--color-text-primary);
		background: var(--color-surface);
		border: 1px solid var(--color-divider);
		border-radius: 10px;
		padding: 8px 10px;
	}

	.hour-select:disabled {
		opacity: 0.45;
	}

	.member-row {
		display: flex;
		align-items: center;
		gap: 12px;
		padding: 14px 16px;
		border-bottom: 1px solid var(--color-divider);
	}

	.member-row:last-child {
		border-bottom: none;
	}

	.member-text {
		flex: 1;
		min-width: 0;
	}

	.member-name {
		font-size: 14.5px;
		font-weight: 600;
		color: var(--color-text-primary);
		display: flex;
		align-items: center;
		gap: 6px;
	}

	.you-tag {
		font-size: 12px;
		font-weight: 500;
		color: var(--color-text-tertiary);
	}

	.member-joined {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin-top: 2px;
	}

	.admin-pill {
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

	.inline-confirm-wrap {
		display: flex;
		flex-direction: column;
		gap: 8px;
		flex-shrink: 0;
	}

	.confirm-prompt {
		font-size: 12.5px;
		color: var(--color-text-secondary);
		margin: 0;
	}

	.inline-confirm {
		display: flex;
		align-items: center;
		gap: 8px;
		flex-shrink: 0;
	}

	.inline-confirm.full {
		width: 100%;
	}

	.confirm-cancel {
		background: none;
		border: 1px solid rgba(255, 255, 255, 0.2);
		color: var(--color-text-primary);
		border-radius: var(--radius-pill);
		padding: 8px 14px;
		font-size: 13px;
		font-weight: 600;
		cursor: pointer;
	}

	.invite-card {
		background: var(--color-surface);
		border-radius: var(--radius-card);
		padding: 24px 20px;
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 12px;
	}

	.invite-label {
		font-size: 12px;
		font-weight: 700;
		letter-spacing: 0.08em;
		text-transform: uppercase;
		color: var(--color-text-tertiary);
	}

	.invite-code {
		font-size: 26px;
		font-weight: 800;
		letter-spacing: 0.08em;
		color: var(--color-sage);
	}

	.invite-actions {
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 10px;
		width: 100%;
	}

	.danger-zone {
		display: flex;
		flex-direction: column;
		gap: 8px;
		margin-top: 8px;
	}

	.helper {
		font-size: 12.5px;
		color: var(--color-text-tertiary);
		margin: 0;
		text-align: center;
	}

	.error {
		font-size: 13px;
		color: var(--color-danger);
		margin: 0;
	}
</style>
