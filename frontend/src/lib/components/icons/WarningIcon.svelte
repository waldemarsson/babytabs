<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = 'var(--color-warning)', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- The non-colour cue that sits beside the warning copy on the label row (`StatusTile`'s
     `warning` skin) — a triangle-and-exclamation glyph so the state reads without relying on the
     amber tint alone. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<path
		d="M9 2.6 15.8 14.4a1 1 0 0 1-.87 1.5H3.07a1 1 0 0 1-.87-1.5L9 2.6Z"
		stroke={color}
		stroke-width={strokeWidth}
		stroke-linecap="round"
		stroke-linejoin="round"
	/>
	<path d="M9 7.2v3.4" stroke={color} stroke-width={strokeWidth} stroke-linecap="round" />
	<circle cx="9" cy="13" r="0.9" fill={color} />
</svg>
