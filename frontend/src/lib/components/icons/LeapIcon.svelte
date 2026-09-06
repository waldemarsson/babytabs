<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = '#c9cbce', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- A leap: an arc springing up over a gap, landing higher than it started. Deliberately unlike
     GrowthIcon's steady trend line — a leap is a jump with a hard week in the middle, not a slope. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<path
		d="M2.6 13.2c2.6 0 3.6-8 6.4-8s3.8 8 6.4 8"
		stroke={color}
		stroke-width={strokeWidth}
		stroke-linecap="round"
		stroke-linejoin="round"
	/>
	<circle cx="9" cy="5.2" r="1.35" fill={color} />
</svg>
