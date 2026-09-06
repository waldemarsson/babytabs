namespace BabyTabs.Domain.Leaps;

using BabyTabs.Domain.Common;

/// <summary>Read-model projection of a leap mark, carrying the marker's display name so the
/// overview can attribute it without a second lookup.</summary>
/// <param name="LeapNumber">Which leap in the catalogue, 1–10.</param>
/// <param name="Mark">What the caregiver recorded.</param>
/// <param name="MarkedAt">UTC instant the mark was last set.</param>
/// <param name="MarkedByName">Display name of the member who set it, if known.</param>
public sealed record BabyLeapMarkRecord(
    int LeapNumber,
    LeapMark Mark,
    DateTimeOffset MarkedAt,
    string? MarkedByName);

/// <summary>Reads and writes caregiver marks against development leaps.</summary>
/// <remarks>
/// Every method takes the calling user id and resolves the baby through that user's household, so
/// a baby in someone else's household is not found rather than forbidden — matching how the baby
/// endpoints already behave, and leaking nothing about whether the id exists.
/// </remarks>
public interface ILeapService
{
    /// <summary>All marks recorded for a baby. Leaps with no mark are simply absent.</summary>
    public Task<Result<IReadOnlyList<BabyLeapMarkRecord>>> GetMarksAsync(
        Guid userId,
        Guid babyId,
        CancellationToken cancellationToken);

    /// <summary>Records or replaces the mark on one leap.</summary>
    public Task<Result<BabyLeapMarkRecord>> SetMarkAsync(
        Guid userId,
        Guid babyId,
        int leapNumber,
        LeapMark mark,
        CancellationToken cancellationToken);

    /// <summary>Removes the mark on one leap, returning it to its age-derived status. Clearing a
    /// leap that carries no mark succeeds with <see langword="false"/> rather than failing — the
    /// caller's intent is already satisfied — matching <c>RemoveBabyAsync</c>'s bool result.</summary>
    public Task<Result<bool>> ClearMarkAsync(
        Guid userId,
        Guid babyId,
        int leapNumber,
        CancellationToken cancellationToken);
}
