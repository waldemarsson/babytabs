<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = '#c9cbce', strokeWidth = 1.6 }: Props = $props();
</script>

<svg width={size} height={size} viewBox="0 0 18 18">
	<rect
		x="2"
		y="5"
		width="14"
		height="10"
		rx="5"
		fill="none"
		stroke={color}
		stroke-width={strokeWidth}
	/>
</svg>
