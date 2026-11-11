namespace BabyTabs.Domain.Events;

/// <summary>Read-model projection of a single timeline entry (mvp.md §13.2 example).</summary>
/// <param name="Id">Event id.</param>
/// <param name="Type">Event kind.</param>
/// <param name="StartTime">Start timestamp.</param>
/// <param name="EndTime">End timestamp; <see langword="null"/> if still active.</param>
/// <param name="Notes">Optional free-text note.</param>
/// <param name="Detail">Type-specific display detail.</param>
/// <param name="LoggedByName">Display name of the user who created the event, when available.</param>
/// <param name="DayMinutes">Minutes of this event that fall inside the Stockholm day it was read
/// for. Set only by <see cref="IEventService.GetEventsForDateAsync"/>, and only for sleep and
/// breastfeed — a session crossing midnight is listed on every day it overlaps, counting just that
/// day's share (a still-running one clipped to now). <see langword="null"/> for instant kinds and
/// on every non-day-scoped read (mutation responses).</param>
public sealed record EventRecord(
    Guid Id,
    EventType Type,
    DateTimeOffset StartTime,
    DateTimeOffset? EndTime,
    string? Notes,
    EventDetailRecord Detail,
    string? LoggedByName,
    int? DayMinutes = null);

/// <summary>Base type for a timeline entry's type-specific display detail.</summary>
public abstract record EventDetailRecord;

/// <summary>Sleep timeline detail.</summary>
/// <param name="DurationMinutes">Elapsed/total minutes.</param>
/// <param name="IsActive">Whether the sleep session is still ongoing.</param>
public sealed record SleepDetailRecord(int DurationMinutes, bool IsActive) : EventDetailRecord;

/// <summary>Bottle feed timeline detail.</summary>
/// <param name="AmountMl">Bottle amount in milliliters.</param>
public sealed record BottleDetailRecord(int AmountMl) : EventDetailRecord;

/// <summary>Breastfeed timeline detail.</summary>
/// <param name="DurationMinutes">Total elapsed/session minutes across both sides.</param>
/// <param name="LeftMinutes">Minutes on the left side.</param>
/// <param name="RightMinutes">Minutes on the right side.</param>
/// <param name="IsActive">Whether the session is still ongoing.</param>
/// <param name="Segments">The session's side segments, oldest first — the same list the edit path
/// replaces. Carried on the read model because the minute totals above are lossy: they can't say
/// which side came first, where the pauses fell, or how a session should be prefilled into an
/// editor. An active session's open segment appears here with a <see langword="null"/>
/// <see cref="BreastSegment.EndedAt"/>.</param>
public sealed record BreastfeedDetailRecord(
    int DurationMinutes,
    int LeftMinutes,
    int RightMinutes,
    bool IsActive,
    IReadOnlyList<BreastSegment> Segments) : EventDetailRecord;

/// <summary>Diaper timeline detail.</summary>
/// <param name="DiaperType">One of <c>"pee"</c>, <c>"poop"</c>, <c>"both"</c>, <c>"empty"</c>.</param>
/// <param name="Size">The content amount, or <see langword="null"/> for an empty diaper.</param>
public sealed record DiaperDetailRecord(string DiaperType, DiaperSize? Size) : EventDetailRecord;

/// <summary>Weight detail. Only ever reached via the generic <c>PATCH /events/{id}</c> response —
/// weight never appears on the Today day timeline (see <see cref="EventTypeSets"/>).</summary>
/// <param name="Grams">The measured weight in grams.</param>
public sealed record WeightDetailRecord(int Grams) : EventDetailRecord;

/// <summary>Vitamin D timeline detail.</summary>
/// <param name="Drops">The number of drops given (always <see cref="VitaminDData.DailyDrops"/> for
/// any write this codebase produces).</param>
public sealed record VitaminDDetailRecord(int Drops) : EventDetailRecord;
