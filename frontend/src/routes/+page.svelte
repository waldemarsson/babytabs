<script lang="ts">
	type Status = 'loading' | 'ok' | 'error';

	let status: Status = $state('loading');
	let detail: string = $state('');

	$effect(() => {
		fetch('/api/health')
			.then(async (res) => {
				detail = await res.text();
				status = res.ok ? 'ok' : 'error';
			})
			.catch((err) => {
				detail = err instanceof Error ? err.message : String(err);
				status = 'error';
			});
	});
</script>

<h1>BabyTabs</h1>

<p>API health check: <strong>{status}</strong></p>
{#if detail}
	<pre>{detail}</pre>
{/if}
