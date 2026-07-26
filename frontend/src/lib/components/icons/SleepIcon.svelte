<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
		strokeWidth?: number;
	}

	let { size = 18, color = 'var(--color-sage)', strokeWidth = 1.6 }: Props = $props();
</script>

<!-- Crescent moon: a circle at (9,9) r6.2 with a second circle at (12.4,5.6) r5.6 cut out of it.
     The two arcs meet at the circles' intersection points, (7.44,3) and (15,10.56).
     MoonIcon stays a solid silhouette — it sits on a filled sage button where an outline
     would disappear; this one is the line-art member of the timeline/hero icon set. -->
<svg width={size} height={size} viewBox="0 0 18 18" fill="none">
	<path
		d="M7.44 3A6.2 6.2 0 1 0 15 10.56 5.6 5.6 0 0 1 7.44 3Z"
		stroke={color}
		stroke-width={strokeWidth}
		stroke-linecap="round"
		stroke-linejoin="round"
	/>
</svg>
