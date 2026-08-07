<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 16, color = 'var(--color-danger)', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- Wi-Fi arcs plus a dot, struck through corner to corner. Used at two sizes: inline in the
     offline banner, and enlarged on the unreachable screen. -->
<svg width={size} height={size} viewBox="0 0 16 16" fill="none" aria-hidden="true">
	<path
		d="M1 5.5C4 2.5 12 2.5 15 5.5M3.5 8C5.5 6 10.5 6 12.5 8M6 10.5C7 9.5 9 9.5 10 10.5"
		stroke={color}
		stroke-width={strokeWidth}
		stroke-linecap="round"
	/>
	<circle cx="8" cy="13" r="1.1" fill={color} />
	<path d="M1 1l14 14" stroke={color} stroke-width={strokeWidth} />
</svg>
