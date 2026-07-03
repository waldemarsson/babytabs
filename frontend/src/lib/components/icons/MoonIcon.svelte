<script lang="ts">
	interface Props {
		size?: number;
		color?: string;
	}

	let { size = 18, color = 'var(--color-sage-text-on)' }: Props = $props();
</script>

<svg width={size} height={size} viewBox="0 0 18 18">
	<path d="M15 10.5A6.5 6.5 0 017.5 3 6.5 6.5 0 1015 10.5z" fill={color} />
</svg>
