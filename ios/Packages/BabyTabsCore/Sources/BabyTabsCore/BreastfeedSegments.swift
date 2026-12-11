import Foundation

/// A segment editor row. A time is `nil` until it is picked, so a new row is incomplete until
/// both are set (the PWA's blank `datetime-local` value).
public struct EditableSegment: Equatable, Sendable {
    public var side: BreastSide
    public var startedAt: Date?
    public var endedAt: Date?

    public init(side: BreastSide, startedAt: Date? = nil, endedAt: Date? = nil) {
        self.side = side
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

/// Why a segment list can't be saved; `index` is the offending row, `nil` for whole-list rules.
public struct SegmentValidationError: Equatable, Sendable {
    public enum Rule: Sendable { case empty, overMax, incomplete, endsBeforeStart, overlapping }
    public var rule: Rule
    public var index: Int? = nil

    public init(rule: Rule, index: Int? = nil) {
        self.rule = rule
        self.index = index
    }
}

public struct SegmentSummary: Equatable, Sendable {
    public var totalMinutes = 0
    public var leftMinutes = 0
    public var rightMinutes = 0
    /// The window's bounds; `nil` while no row is complete.
    public var startedAt: Date?
    public var endedAt: Date?

    public init(
        totalMinutes: Int = 0, leftMinutes: Int = 0, rightMinutes: Int = 0, startedAt: Date? = nil, endedAt: Date? = nil
    ) {
        self.totalMinutes = totalMinutes
        self.leftMinutes = leftMinutes
        self.rightMinutes = rightMinutes
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

/// A port of `frontend/src/lib/breastfeed-segments.ts`: the breastfeed segment editor's rules.
public enum BreastfeedSegments {
    /// Mirrors `EfEventService.MaxSegments`.
    public static let maxSegments = 20

    /// The first rule the list breaks, or `nil` when it can be saved. The order is the service's
    /// (`EfEventService.ValidateSegments`), so a list breaking several rules reports the same one
    /// on both sides. The side and date-range rules are the server's alone.
    public static func validate(_ segments: [EditableSegment]) -> SegmentValidationError? {
        if segments.isEmpty { return SegmentValidationError(rule: .empty) }
        if segments.count > maxSegments { return SegmentValidationError(rule: .overMax) }
        for (index, segment) in segments.enumerated() {
            guard let start = segment.startedAt, let end = segment.endedAt else {
                return SegmentValidationError(rule: .incomplete, index: index)
            }
            if end < start { return SegmentValidationError(rule: .endsBeforeStart, index: index) }
        }
        // Out-of-order rows are rejected rather than sorted, like the service.
        for index in segments.indices.dropFirst() {
            if let start = segments[index].startedAt, let previousEnd = segments[index - 1].endedAt, start < previousEnd
            {
                return SegmentValidationError(rule: .overlapping, index: index)
            }
        }
        return nil
    }

    /// The live summary line, computed like the backend: per side, rounded once, gaps excluded.
    /// Incomplete rows are skipped so a half-set new row doesn't blank it.
    public static func summarize(_ segments: [EditableSegment]) -> SegmentSummary {
        let complete = segments.compactMap { row -> (side: BreastSide, start: Date, end: Date)? in
            guard let start = row.startedAt, let end = row.endedAt else { return nil }
            return (row.side, start, end)
        }
        guard let first = complete.first, let last = complete.last else { return SegmentSummary() }
        func minutes(_ side: BreastSide) -> Int {
            Int(
                (complete.filter { $0.side == side }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 60)
                    .rounded())
        }
        let left = minutes(.left)
        let right = minutes(.right)
        return SegmentSummary(
            totalMinutes: left + right, leftMinutes: left, rightMinutes: right, startedAt: first.start,
            endedAt: last.end)
    }

    /// A fetched session's rows. An unclosed segment is dropped: the editor is for completed
    /// sessions, and a running one opens its live screen instead.
    public static func toEditable(_ segments: [BreastSegment]) -> [EditableSegment] {
        segments.compactMap { segment in
            segment.endedAt.map { EditableSegment(side: segment.side, startedAt: segment.startedAt, endedAt: $0) }
        }
    }

    /// The wire shape; call only once `validate` returned `nil`, so every row is complete.
    public static func toRequest(_ segments: [EditableSegment]) -> [BreastSegment] {
        segments.compactMap { row in
            row.startedAt.map { BreastSegment(side: row.side, startedAt: $0, endedAt: row.endedAt) }
        }
    }

    /// PWA `addSegment`: a blank row on the side the session last used.
    public static func adding(to segments: [EditableSegment]) -> [EditableSegment] {
        segments + [EditableSegment(side: segments.last?.side ?? .left)]
    }
}
