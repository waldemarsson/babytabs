<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = 'var(--color-sage)', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- Breast seen head-on: outlined circle with the nipple concentric at its centre. The dot stays
     filled rather than stroked so it reads as a dot and not a ring at the 12–14px timeline size. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<circle cx="9" cy="9" r="5.6" stroke={color} stroke-width={strokeWidth} />
	<circle cx="9" cy="9" r="1.3" fill={color} />
</svg>
