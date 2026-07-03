<script lang="ts">
	interface Props {
		initial: string;
		size?: number;
		background?: string;
		color?: string;
		fontSize?: number;
	}

	let {
		initial,
		size = 36,
		background = 'var(--color-surface-alt)',
		color = 'var(--color-text-secondary)',
		fontSize = 13
	}: Props = $props();
</script>

<div
	class="avatar"
	style:width="{size}px"
	style:height="{size}px"
	style:background
	style:color
	style:font-size="{fontSize}px"
>
	{initial}
</div>

<style>
	.avatar {
		border-radius: 999px;
		display: flex;
		align-items: center;
		justify-content: center;
		font-weight: 700;
		flex-shrink: 0;
	}
</style>
