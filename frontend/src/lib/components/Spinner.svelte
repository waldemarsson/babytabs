<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
	}

	let { size = 16, color = 'currentColor' }: Props = $props();
</script>

<svg width={size} height={size} viewBox="0 0 24 24" class="spinner" aria-hidden="true">
	<circle
		cx="12"
		cy="12"
		r="9"
		fill="none"
		stroke={color}
		stroke-width="3"
		stroke-linecap="round"
		stroke-dasharray="42 100"
	/>
</svg>

<style>
	.spinner {
		animation: spin 0.7s linear infinite;
	}

	@keyframes spin {
		to {
			transform: rotate(360deg);
		}
	}
</style>
