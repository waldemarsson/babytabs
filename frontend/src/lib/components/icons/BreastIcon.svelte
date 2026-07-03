<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
	}

	let { size = 18, color = 'var(--color-sage)' }: Props = $props();
</script>

<svg width={size} height={size} viewBox="0 0 18 18">
	<circle cx="7.2" cy="9" r="5.4" fill={color} />
	<circle cx="12.6" cy="9" r="5.4" fill={color} opacity="0.6" />
</svg>
