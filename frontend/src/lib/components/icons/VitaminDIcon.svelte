<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = 'var(--color-lavender)', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- A single drop, tip up — distinguishes the dose from the round glyphs (sleep/feed/diaper)
     already on the timeline and status row. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<path
		d="M9 2.6C9 2.6 4 8.9 4 11.8a5 5 0 0 0 10 0C14 8.9 9 2.6 9 2.6Z"
		stroke={color}
		stroke-width={strokeWidth}
		stroke-linecap="round"
		stroke-linejoin="round"
	/>
</svg>
