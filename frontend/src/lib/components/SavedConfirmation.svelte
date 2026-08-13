<script lang="ts">
	import { t } from '#lib/i18n/state.svelte.js';

	interface SecondaryAction {
		label: string;
		onclick: () => void;
	}

	interface Props {
		accentColor: string;
		tintBackground: string;
		title: string;
		subtitle: string;
		secondaryAction?: SecondaryAction;
		/** Label for the primary "back" action; defaults to "Back to Today" for the Today quick-action
		 *  screens. Screens that return somewhere else on success (e.g. the growth screens, which
		 *  return to `/growth`) pass their own label instead. */
		backLabel?: string;
		onBackToToday: () => void;
	}

	let {
		accentColor,
		tintBackground,
		title,
		subtitle,
		secondaryAction,
		backLabel,
		onBackToToday
	}: Props = $props();
</script>

{#snippet checkmark()}
	<svg width="30" height="30" viewBox="0 0 30 30">
		<path
			d="M6 15l6 6 12-13"
			fill="none"
			stroke={accentColor}
			stroke-width="3"
			stroke-linecap="round"
			stroke-linejoin="round"
		/>
	</svg>
{/snippet}

<div class="saved-screen">
	<div class="icon-circle" style:background={tintBackground}>
		{@render checkmark()}
	</div>
	<div class="text">
		<div class="title">{title}</div>
		<div class="subtitle">{subtitle}</div>
	</div>
	<div class="actions">
		{#if secondaryAction}
			<button class="action-link" onclick={secondaryAction.onclick}>
				{secondaryAction.label}
			</button>
			<span class="divider">·</span>
		{/if}
		<button class="action-link primary" onclick={onBackToToday}>
			{backLabel ?? t().common.backToToday}
		</button>
	</div>
</div>

<style>
	.saved-screen {
		flex: 1;
		box-sizing: border-box;
		padding: 0 28px;
		display: flex;
		flex-direction: column;
		align-items: center;
		justify-content: center;
		gap: 18px;
	}

	.icon-circle {
		width: 68px;
		height: 68px;
		border-radius: 999px;
		display: flex;
		align-items: center;
		justify-content: center;
		flex-shrink: 0;
	}

	.text {
		text-align: center;
	}

	.title {
		font-size: 20px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin-bottom: 6px;
	}

	.subtitle {
		font-size: 14.5px;
		color: var(--color-text-secondary);
	}

	.actions {
		display: flex;
		align-items: center;
		gap: 10px;
		margin-top: 6px;
	}

	.action-link {
		background: none;
		border: none;
		padding: 0;
		cursor: pointer;
		font-size: 13.5px;
		font-weight: 600;
		color: var(--color-text-secondary);
	}

	.action-link.primary {
		color: var(--color-sage);
	}

	.divider {
		color: #565b60;
	}
</style>
