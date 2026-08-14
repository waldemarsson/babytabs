<script lang="ts">
	import OfflineIcon from './icons/OfflineIcon.svelte';
	import { t } from '#lib/i18n/state.svelte.js';
</script>

<div class="offline-banner">
	<OfflineIcon />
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
