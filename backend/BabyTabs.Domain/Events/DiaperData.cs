namespace BabyTabs.Domain.Events;

/// <summary>
/// Shape stored in <see cref="BabyEvent.Data"/> for <see cref="EventType.Diaper"/> events
/// (mvp.md §10.2) — booleans, not an enum. Notes live on the generic <see cref="BabyEvent.Notes"/>
/// column (shared across all event types per §11.1), not nested here.
/// </summary>
/// <param name="Pee">Whether the diaper contained pee.</param>
/// <param name="Poop">Whether the diaper contained poop.</param>
/// <param name="Size">The amount of contents. Missing only on legacy non-empty records.</param>
public sealed record DiaperData(bool Pee, bool Poop, DiaperSize? Size = null);
