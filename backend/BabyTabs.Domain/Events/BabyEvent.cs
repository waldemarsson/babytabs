namespace BabyTabs.Domain.Events;

using BabyTabs.Domain.Households;

/// <summary>
/// A single logged baby-care event — the one generic table backing sleep, feed, and diaper
/// tracking (mvp.md §11). <see cref="Data"/> holds the type-specific payload as raw JSON; the
/// entity itself never interprets it — each write path (R3-R6) and the read side
/// (<c>EfEventService</c>) own their own typed (de)serialization of that column.
/// </summary>
public sealed record BabyEvent
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>Owning baby id.</summary>
    public required Guid BabyId { get; init; }

    /// <summary>Owning baby navigation.</summary>
    public Baby? Baby { get; init; }

    /// <summary>Event kind — sleep, bottle, breast, diaper, weight, or vitamin D.</summary>
    public required EventType Type { get; init; }

    /// <summary>Server-authoritative start timestamp.</summary>
    public required DateTimeOffset StartTime { get; init; }

    /// <summary>Server-authoritative end timestamp; <see langword="null"/> while the event (sleep
    /// or breastfeed segment) is still active.</summary>
    public DateTimeOffset? EndTime { get; init; }

    /// <summary>Id of the household member who logged this event.</summary>
    public required Guid CreatedByUserId { get; init; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;

    /// <summary>UTC last-modified timestamp. Only ever set at creation until R7 adds edits.</summary>
    public DateTimeOffset UpdatedAt { get; init; } = DateTimeOffset.UtcNow;

    /// <summary>Soft-delete marker; excluded from all reads when set (added by R7).</summary>
    public DateTimeOffset? DeletedAt { get; init; }

    /// <summary>Optional free-text note.</summary>
    public string? Notes { get; init; }

    /// <summary>Type-specific payload as raw JSON, stored directly in the <c>Data TEXT NOT NULL</c>
    /// column (guarded by a SQLite JSON-validity CHECK) — e.g. diaper booleans, bottle amount, or
    /// breastfeed segments. See <c>DiaperData</c>/<c>BottleFeedData</c>/<c>BreastFeedData</c> for
    /// the shapes stored here.</summary>
    public required string Data { get; init; } = "{}";
}
