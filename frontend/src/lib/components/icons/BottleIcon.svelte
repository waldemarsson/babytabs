<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
	}

	let { size = 18, color = 'var(--color-peach)' }: Props = $props();
</script>

<svg width={size} height={size} viewBox="0 0 18 18">
	<rect x="6" y="2" width="6" height="4" rx="1.5" fill={color} />
	<rect x="4" y="6" width="10" height="10" rx="4" fill={color} />
</svg>
