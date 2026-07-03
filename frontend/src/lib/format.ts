/** Formats a millisecond duration as "1h 24m" / "55 min" / "3h", matching the design's time labels. */
export function formatDuration(ms: number): string {
	const totalMinutes = Math.max(0, Math.round(ms / 60_000));
	const hours = Math.floor(totalMinutes / 60);
	const minutes = totalMinutes % 60;

	if (hours === 0) return `${minutes} min`;
	if (minutes === 0) return `${hours}h`;
	return `${hours}h ${String(minutes).padStart(2, '0')}m`;
}

export function formatElapsedSince(iso: string, now: Date): string {
	return formatDuration(now.getTime() - new Date(iso).getTime());
}

export function formatRelativeTime(iso: string, now: Date): string {
	return `${formatDuration(now.getTime() - new Date(iso).getTime())} ago`;
}

export function formatClockTime(iso: string): string {
	return new Date(iso).toLocaleTimeString(undefined, {
		hour: '2-digit',
		minute: '2-digit',
		hour12: false
	});
}

export function greeting(now: Date): string {
	const hour = now.getHours();
	if (hour < 12) return 'Good morning';
	if (hour < 18) return 'Good afternoon';
	return 'Good evening';
}
