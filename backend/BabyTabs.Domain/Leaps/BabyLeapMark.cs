namespace BabyTabs.Domain.Leaps;

using BabyTabs.Domain.Households;

/// <summary>
/// One caregiver-recorded mark against one development leap for one baby.
/// </summary>
/// <remarks>
/// The backend stores marks and nothing else: the leap catalogue — which leap is which, and the
/// age window each covers — is client-side content, so correcting a window is a release rather
/// than a migration and the server never needs an opinion about the framework. That is why
/// <see cref="LeapNumber"/> is a plain int with no foreign key: there is no leaps table to point at.
/// </remarks>
public sealed record BabyLeapMark
{
    /// <summary>Lowest valid leap number.</summary>
    public const int MinLeapNumber = 1;

    /// <summary>Highest valid leap number — the catalogue has ten leaps.</summary>
    public const int MaxLeapNumber = 10;

    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>The baby this mark belongs to.</summary>
    public required Guid BabyId { get; init; }

    /// <summary>Owning baby navigation.</summary>
    public Baby? Baby { get; init; }

    /// <summary>Which leap in the catalogue, 1–10.</summary>
    public required int LeapNumber { get; init; }

    // The three settable properties below are the documented exception to this repo's init-only
    // default. Re-marking a leap updates the existing row rather than inserting a second one — the
    // unique index on (BabyId, LeapNumber) would reject that, and a history of who changed their
    // mind about a leap is not something this feature promises to keep. All three move together on
    // every re-mark, so none of them can be init-only.

    /// <summary>What the caregiver said about it. Overwritten when the leap is re-marked.</summary>
    public required LeapMark Mark { get; set; }

    /// <summary>UTC instant the mark was last set — re-stamped on every re-mark, so it is
    /// "last changed", not "first recorded".</summary>
    public DateTimeOffset MarkedAt { get; set; } = DateTimeOffset.UtcNow;

    /// <summary>Which member last set it, so the overview can attribute the mark in a shared
    /// household. Re-assigned when the other member re-marks the same leap.</summary>
    public required Guid MarkedByUserId { get; set; }

    /// <summary>True when <paramref name="leapNumber"/> is inside the catalogue.</summary>
    public static bool IsValidLeapNumber(int leapNumber) =>
        leapNumber is >= MinLeapNumber and <= MaxLeapNumber;
}
