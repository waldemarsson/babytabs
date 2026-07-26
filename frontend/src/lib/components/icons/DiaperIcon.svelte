<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = '#c9cbce', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- Nappy seen from the front: straight waistband across the top, sides tapering down to the
     crotch. The waistband line is what separates this from a generic shield shape — don't drop it. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<g stroke={color} stroke-width={strokeWidth} stroke-linecap="round" stroke-linejoin="round">
		<path d="M3.4 4.5H14.6V7.2C14.6 10.9 12.4 13.2 9 14.3 5.6 13.2 3.4 10.9 3.4 7.2Z" />
		<path d="M3.4 7.2H14.6" />
	</g>
</svg>
