import { getLocaleTag, t } from '$lib/i18n/state.svelte';
import type { DiaperType, EventDetail, FeedDetail } from '$lib/mock/state.svelte';

/** Formats a millisecond duration as "1h 24m" / "55 min" / "3h", matching the design's time labels. */
export function formatDuration(ms: number): string {
	const totalMinutes = Math.max(0, Math.round(ms / 60_000));
	const hours = Math.floor(totalMinutes / 60);
	const minutes = totalMinutes % 60;

	if (hours === 0) return t().duration.minutes(minutes);
	if (minutes === 0) return t().duration.hours(hours);
	return t().duration.hoursAndMinutes(hours, minutes);
}

export function formatElapsedSince(iso: string, now: Date): string {
	return formatDuration(now.getTime() - new Date(iso).getTime());
}

export function formatRelativeTime(iso: string, now: Date): string {
	return t().duration.ago(formatDuration(now.getTime() - new Date(iso).getTime()));
}

export function formatClockTime(iso: string): string {
	return new Date(iso).toLocaleTimeString(getLocaleTag(), {
		hour: '2-digit',
		minute: '2-digit',
		hour12: false
	});
}

export function greeting(now: Date): string {
	const hour = now.getHours();
	if (hour < 12) return t().today.greeting.morning;
	if (hour < 18) return t().today.greeting.afternoon;
	return t().today.greeting.evening;
}

export function formatDiaperType(type: DiaperType): string {
	return t().today.diaperType[type];
}

export function formatFeedSummary(detail: FeedDetail): string {
	if (detail.kind === 'bottle') return t().today.timeline.bottle(detail.amountMl);
	return t().today.timeline.breastfeedShort(detail.leftMinutes, detail.rightMinutes);
}

export function formatEventDescription(detail: EventDetail): string {
	switch (detail.kind) {
		case 'sleep':
			return t().today.timeline.slept(formatDuration(detail.durationMinutes * 60_000));
		case 'bottle':
			return t().today.timeline.bottle(detail.amountMl);
		case 'breastfeed':
			return t().today.timeline.breastfeed(
				formatDuration(detail.durationMinutes * 60_000),
				detail.leftMinutes,
				detail.rightMinutes
			);
		case 'diaper':
			return t().today.timeline.diaper(formatDiaperType(detail.diaperType));
	}
}
