<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
	}

	let { size = 18, color = 'var(--color-sage)' }: Props = $props();
</script>

<svg width={size} height={size} viewBox="0 0 18 18">
	<circle cx="9" cy="9" r="7" fill={color} />
</svg>
