namespace BabyTabs.Domain.Events;

/// <summary>Discriminates the kind of a logged <see cref="BabyEvent"/>. Stored lowercase in Postgres
/// (see the EF conversion in <c>AppDbContext</c>) per the events-table stable contract.</summary>
public enum EventType
{
    /// <summary>A sleep session (nap or overnight).</summary>
    Sleep,

    /// <summary>A bottle feed — an instant event, <c>StartTime == EndTime</c>.</summary>
    Bottle,

    /// <summary>A breastfeeding session — active, paused, or completed; see
    /// <see cref="BreastFeedData"/>.</summary>
    Breast,

    /// <summary>A diaper change.</summary>
    Diaper,

    /// <summary>A weight measurement (growth tracking) — <c>{"grams":N}</c> in <c>Data</c>, no
    /// time component. Deliberately kept off the Today day timeline; see
    /// <see cref="EventTypeSets"/>.</summary>
    Weight,

    /// <summary>A once-per-Stockholm-day vitamin D dose — <c>{"drops":5}</c> in <c>Data</c>, an
    /// instant event (<c>StartTime == EndTime</c>). Unlike <see cref="Weight"/>, this joins
    /// <see cref="EventTypeSets.TimelineKinds"/> and appears on the Today day timeline.</summary>
    VitaminD
}
