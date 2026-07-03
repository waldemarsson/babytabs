<script lang="ts">
	import { t } from '$lib/i18n/state.svelte';
</script>

<div class="offline-banner">
	<svg width="16" height="16" viewBox="0 0 16 16">
		<path
			d="M1 5.5C4 2.5 12 2.5 15 5.5M3.5 8C5.5 6 10.5 6 12.5 8M6 10.5C7 9.5 9 9.5 10 10.5"
			stroke="var(--color-danger)"
			stroke-width="1.6"
			fill="none"
			stroke-linecap="round"
		/>
		<circle cx="8" cy="13" r="1.1" fill="var(--color-danger)" />
		<path d="M1 1l14 14" stroke="var(--color-danger)" stroke-width="1.6" />
	</svg>
	<span>{t().common.offlineBanner}</span>
</div>

<style>
	.offline-banner {
		background: rgba(201, 119, 107, 0.14);
		border: 1px solid rgba(201, 119, 107, 0.35);
		border-radius: 16px;
		padding: 12px 14px;
		display: flex;
		align-items: center;
		gap: 10px;
	}

	.offline-banner span {
		font-size: 12.5px;
		color: #e0b3ac;
		line-height: 1.4;
	}
</style>
