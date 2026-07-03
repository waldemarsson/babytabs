<script lang="ts">
	import { t } from '$lib/i18n/state.svelte';

	interface Props {
		babyName: string;
		title: string;
		onback: () => void;
	}

	let { babyName, title, onback }: Props = $props();
</script>

<div class="header-row">
	<button class="back" onclick={onback} aria-label={t().common.back}>
		<svg width="10" height="16" viewBox="0 0 8 14">
			<path
				d="M7 1L1 7l6 6"
				stroke="#9ba0a6"
				stroke-width="1.8"
				fill="none"
				stroke-linecap="round"
				stroke-linejoin="round"
			/>
		</svg>
	</button>
	<span class="context">{t().log.nowContext(babyName)}</span>
	<span class="spacer"></span>
</div>
<div class="title">{title}</div>

<style>
	.header-row {
		display: flex;
		align-items: center;
		justify-content: space-between;
	}

	.back {
		background: none;
		border: none;
		padding: 4px;
		cursor: pointer;
		display: flex;
	}

	.context {
		font-size: 13px;
		color: var(--color-text-secondary);
	}

	.spacer {
		width: 10px;
	}

	.title {
		font-size: 24px;
		font-weight: 800;
		color: var(--color-text-primary);
		margin: 4px 0 6px;
	}
</style>
