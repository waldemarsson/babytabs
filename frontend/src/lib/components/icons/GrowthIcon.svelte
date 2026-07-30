<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = '#c9cbce', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- Growth chart: an upward trend line with a dot at its newest point, echoing the /growth
     screen's own line chart rather than a generic bar-chart glyph. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<path
		d="M2.6 13.4 7 8.6l3 2.4 5.4-6.4"
		stroke={color}
		stroke-width={strokeWidth}
		stroke-linecap="round"
		stroke-linejoin="round"
	/>
	<circle cx="15.4" cy="4.6" r="1.35" fill={color} />
</svg>
