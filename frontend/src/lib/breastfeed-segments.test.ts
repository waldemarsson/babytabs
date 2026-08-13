import { describe, expect, it } from 'vitest';
import {
	MAX_SEGMENTS,
	summarizeSegments,
	toEditableSegments,
	toRequestSegments,
	validateSegments,
	type EditableSegment
} from '#lib/breastfeed-segments.js';
import { toDatetimeLocalValue } from '#lib/format.js';

function segment(
	side: EditableSegment['side'],
	startedAt: string,
	endedAt: string
): EditableSegment {
	return { side, startedAt, endedAt };
}

describe('validateSegments', () => {
	it('accepts a single complete segment', () => {
		expect(validateSegments([segment('left', '2026-07-02T08:00', '2026-07-02T08:20')])).toBeNull();
	});

	it('accepts consecutive segments that touch exactly', () => {
		expect(
			validateSegments([
				segment('left', '2026-07-02T08:00', '2026-07-02T08:20'),
				segment('right', '2026-07-02T08:20', '2026-07-02T08:35')
			])
		).toBeNull();
	});

	it('accepts a gap between segments, which is a pause', () => {
		expect(
			validateSegments([
				segment('left', '2026-07-02T08:00', '2026-07-02T08:10'),
				segment('left', '2026-07-02T08:25', '2026-07-02T08:35')
			])
		).toBeNull();
	});

	it('accepts a zero-length segment, matching the service’s "end >= start"', () => {
		expect(validateSegments([segment('left', '2026-07-02T08:00', '2026-07-02T08:00')])).toBeNull();
	});

	it('rejects an empty list', () => {
		expect(validateSegments([])).toEqual({ rule: 'empty', index: null });
	});

	it('rejects more than the maximum number of segments', () => {
		const tooMany = Array.from({ length: MAX_SEGMENTS + 1 }, (_, i) =>
			segment(
				'left',
				`2026-07-02T${String(6 + i).padStart(2, '0')}:00`,
				`2026-07-02T${String(6 + i).padStart(2, '0')}:30`
			)
		);
		expect(validateSegments(tooMany)).toEqual({ rule: 'over-max', index: null });
	});

	it('rejects a row with a blank start, naming that row', () => {
		expect(
			validateSegments([
				segment('left', '2026-07-02T08:00', '2026-07-02T08:20'),
				segment('right', '', '2026-07-02T08:35')
			])
		).toEqual({ rule: 'incomplete', index: 1 });
	});

	it('rejects a row with a blank end, naming that row', () => {
		expect(validateSegments([segment('left', '2026-07-02T08:00', '')])).toEqual({
			rule: 'incomplete',
			index: 0
		});
	});

	// Date.parse returns NaN for these, and NaN fails every comparison silently — without an
	// explicit finite check they would pass validation and be sent to the server.
	it.each(['not-a-date', '2026-13-45T99:99', 'T08:00'])(
		'rejects an unparseable timestamp (%s) rather than letting it through',
		(bad) => {
			expect(validateSegments([segment('left', bad, '2026-07-02T08:20')])).toEqual({
				rule: 'incomplete',
				index: 0
			});
		}
	);

	it('rejects an unparseable end even when the start is valid', () => {
		expect(validateSegments([segment('left', '2026-07-02T08:00', 'nonsense')])).toEqual({
			rule: 'incomplete',
			index: 0
		});
	});

	it('does not let an unparseable row mask a later overlap check', () => {
		// The bad row must be reported, not skipped past into the ordering loop where NaN
		// comparisons would quietly approve both rows.
		expect(
			validateSegments([
				segment('left', 'garbage', 'garbage'),
				segment('right', '2026-07-02T08:00', '2026-07-02T08:30')
			])
		).toEqual({ rule: 'incomplete', index: 0 });
	});

	it('rejects a segment that ends before it starts', () => {
		expect(validateSegments([segment('left', '2026-07-02T08:20', '2026-07-02T08:00')])).toEqual({
			rule: 'ends-before-start',
			index: 0
		});
	});

	it('rejects overlapping segments, naming the later row', () => {
		expect(
			validateSegments([
				segment('left', '2026-07-02T08:00', '2026-07-02T08:20'),
				segment('right', '2026-07-02T08:10', '2026-07-02T08:35')
			])
		).toEqual({ rule: 'overlapping', index: 1 });
	});

	it('rejects segments given out of chronological order rather than sorting them', () => {
		expect(
			validateSegments([
				segment('left', '2026-07-02T09:00', '2026-07-02T09:20'),
				segment('right', '2026-07-02T08:00', '2026-07-02T08:30')
			])
		).toEqual({ rule: 'overlapping', index: 1 });
	});

	// Rule order is a contract with the backend: a list breaking several rules must report the same
	// one on both sides, or the error would change under the caregiver on save.
	describe('rule precedence matches the service', () => {
		it('reports over-max before any per-row problem', () => {
			const tooMany = Array.from({ length: MAX_SEGMENTS + 1 }, () =>
				segment('left', '', '2026-07-02T08:00')
			);
			expect(validateSegments(tooMany)).toEqual({ rule: 'over-max', index: null });
		});

		it('reports an incomplete row before an inverted one later in the list', () => {
			expect(
				validateSegments([
					segment('left', '', ''),
					segment('right', '2026-07-02T09:00', '2026-07-02T08:00')
				])
			).toEqual({ rule: 'incomplete', index: 0 });
		});

		it('reports an inverted row before an overlap it also causes', () => {
			expect(
				validateSegments([
					segment('left', '2026-07-02T08:30', '2026-07-02T08:00'),
					segment('right', '2026-07-02T08:10', '2026-07-02T08:40')
				])
			).toEqual({ rule: 'ends-before-start', index: 0 });
		});
	});
});

describe('summarizeSegments', () => {
	it('totals minutes per side and overall', () => {
		expect(
			summarizeSegments([
				segment('left', '2026-07-02T08:00', '2026-07-02T08:20'),
				segment('right', '2026-07-02T08:20', '2026-07-02T08:35')
			])
		).toEqual({
			totalMinutes: 35,
			leftMinutes: 20,
			rightMinutes: 15,
			startedAt: '2026-07-02T08:00',
			endedAt: '2026-07-02T08:35'
		});
	});

	it('sums two stretches on the same side', () => {
		const summary = summarizeSegments([
			segment('left', '2026-07-02T08:00', '2026-07-02T08:10'),
			segment('left', '2026-07-02T08:25', '2026-07-02T08:35')
		]);
		expect(summary.leftMinutes).toBe(20);
		expect(summary.rightMinutes).toBe(0);
	});

	it('excludes the pause gap from the totals but not from the window', () => {
		const summary = summarizeSegments([
			segment('left', '2026-07-02T08:00', '2026-07-02T08:10'),
			segment('left', '2026-07-02T08:20', '2026-07-02T08:30')
		]);
		// 30 minutes of wall clock, 20 of feeding.
		expect(summary.totalMinutes).toBe(20);
		expect(summary.startedAt).toBe('2026-07-02T08:00');
		expect(summary.endedAt).toBe('2026-07-02T08:30');
	});

	it('ignores incomplete rows instead of throwing', () => {
		const summary = summarizeSegments([
			segment('left', '2026-07-02T08:00', '2026-07-02T08:20'),
			segment('right', '2026-07-02T08:20', '')
		]);
		expect(summary.totalMinutes).toBe(20);
		expect(summary.rightMinutes).toBe(0);
		expect(summary.endedAt).toBe('2026-07-02T08:20');
	});

	it('reports zeros and no window when nothing is complete', () => {
		expect(summarizeSegments([segment('left', '', '')])).toEqual({
			totalMinutes: 0,
			leftMinutes: 0,
			rightMinutes: 0,
			startedAt: null,
			endedAt: null
		});
	});

	it('rounds once per side, as the backend does', () => {
		// Two 30-second stretches on the same side: rounding each would give 1+1=2 wrong ways;
		// rounding the side's summed 1.0 gives 1.
		const summary = summarizeSegments([
			segment('left', '2026-07-02T08:00:00', '2026-07-02T08:00:30'),
			segment('left', '2026-07-02T08:01:00', '2026-07-02T08:01:30')
		]);
		expect(summary.leftMinutes).toBe(1);
	});
});

// Guards the fix for the import cycle `locales/en` → `breastfeed-segments` → `format` →
// `i18n/state.svelte` → `locales/en`. The dictionary must not reach back into a lib module: if it
// does, and the dictionary is the module entered first, `en` is read from its own temporal dead
// zone and every screen fails to boot. Importing it first here is what makes that observable.
describe('locale dictionary independence', () => {
	it('builds its segment error strings without importing this module', async () => {
		const { en } = await import('#lib/i18n/locales/en.js');
		expect(en.log.breastfeed.errors.overMax(MAX_SEGMENTS)).toContain(String(MAX_SEGMENTS));
	});
});

describe('toEditableSegments', () => {
	it('turns a fetched session into one editable row per segment, in order', () => {
		const rows = toEditableSegments([
			{ side: 'left', startedAt: '2026-07-02T06:00:00Z', endedAt: '2026-07-02T06:20:00Z' },
			{ side: 'right', startedAt: '2026-07-02T06:20:00Z', endedAt: '2026-07-02T06:35:00Z' }
		]);

		expect(rows.map((row) => row.side)).toEqual(['left', 'right']);
		expect(rows[0]?.startedAt).toBe(toDatetimeLocalValue('2026-07-02T06:00:00Z'));
		expect(rows[1]?.endedAt).toBe(toDatetimeLocalValue('2026-07-02T06:35:00Z'));
	});

	it('drops an unclosed segment rather than making a row with a blank end', () => {
		const rows = toEditableSegments([
			{ side: 'left', startedAt: '2026-07-02T06:00:00Z', endedAt: '2026-07-02T06:20:00Z' },
			{ side: 'right', startedAt: '2026-07-02T06:20:00Z', endedAt: null }
		]);

		expect(rows).toHaveLength(1);
		expect(rows[0]?.side).toBe('left');
	});

	it('produces rows that validate, so a freshly loaded session can be saved untouched', () => {
		const rows = toEditableSegments([
			{ side: 'left', startedAt: '2026-07-02T06:00:00Z', endedAt: '2026-07-02T06:20:00Z' },
			{ side: 'right', startedAt: '2026-07-02T06:25:00Z', endedAt: '2026-07-02T06:35:00Z' }
		]);

		expect(validateSegments(rows)).toBeNull();
	});

	it('returns no rows for a session with no segments', () => {
		expect(toEditableSegments([])).toEqual([]);
	});
});

describe('toRequestSegments', () => {
	it('converts each row to ISO timestamps and keeps the side and order', () => {
		const request = toRequestSegments([
			segment('left', '2026-07-02T08:00', '2026-07-02T08:20'),
			segment('right', '2026-07-02T08:20', '2026-07-02T08:35')
		]);

		expect(request.map((s) => s.side)).toEqual(['left', 'right']);
		expect(request[0]?.startedAt).toBe(new Date('2026-07-02T08:00').toISOString());
		expect(request[1]?.endedAt).toBe(new Date('2026-07-02T08:35').toISOString());
	});
});
