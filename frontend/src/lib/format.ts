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

export function toDatetimeLocalValue(iso: string): string {
	const date = new Date(iso);
	const year = date.getFullYear();
	const month = String(date.getMonth() + 1).padStart(2, '0');
	const day = String(date.getDate()).padStart(2, '0');
	const hours = String(date.getHours()).padStart(2, '0');
	const minutes = String(date.getMinutes()).padStart(2, '0');
	return `${year}-${month}-${day}T${hours}:${minutes}`;
}

export function fromDatetimeLocalValue(value: string): string {
	const date = new Date(value);
	return date.toISOString();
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

/** Formats an elapsed duration as "MM:SS" for a live-ticking timer (the current-side card on the
 *  active breastfeed screen) — digits and a colon only, so no locale key is needed. */
export function formatTimer(ms: number): string {
	const totalSeconds = Math.max(0, Math.round(ms / 1000));
	const minutes = Math.floor(totalSeconds / 60);
	const seconds = totalSeconds % 60;
	return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`;
}

/** Orders a breastfeed's two sides by descending minutes (matches both the design's "L10/R8" and
 *  "R9/L8" examples — the side with more time always comes first). */
export function sortedBreastSides(
	leftMinutes: number,
	rightMinutes: number
): [firstLabel: string, firstMinutes: number, secondLabel: string, secondMinutes: number] {
	const breast = t().today.breast;
	return leftMinutes >= rightMinutes
		? [breast.leftAbbr, leftMinutes, breast.rightAbbr, rightMinutes]
		: [breast.rightAbbr, rightMinutes, breast.leftAbbr, leftMinutes];
}

export function formatFeedSummary(detail: FeedDetail): string {
	if (detail.kind === 'bottle') return t().today.timeline.bottle(detail.amountMl);
	return t().today.timeline.breastfeedShort(
		...sortedBreastSides(detail.leftMinutes, detail.rightMinutes)
	);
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
				...sortedBreastSides(detail.leftMinutes, detail.rightMinutes)
			);
		case 'diaper':
			return t().today.timeline.diaper(formatDiaperType(detail.diaperType));
	}
}
