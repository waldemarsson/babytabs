<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = 'var(--color-peach)', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- Baby bottle: teat on top, then the collar ring, then the rounded body. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<g stroke={color} stroke-width={strokeWidth} stroke-linecap="round" stroke-linejoin="round">
		<path d="M7.6 4.3V3.4a1.4 1.4 0 0 1 2.8 0v0.9" />
		<rect x="5.9" y="4.3" width="6.2" height="11.3" rx="2.6" />
		<path d="M6.1 7.1h5.8" />
	</g>
</svg>
