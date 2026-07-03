namespace BabyTabs.Domain.Households;

/// <summary>Membership of a user in a household.</summary>
public sealed record HouseholdMember
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>Owning household id.</summary>
    public required Guid HouseholdId { get; init; }

    /// <summary>Owning household navigation.</summary>
    public Household? Household { get; init; }

    /// <summary>User id of the caregiver.</summary>
    public required Guid UserId { get; init; }

    /// <summary>True when this member can administer household settings.</summary>
    public required bool IsAdmin { get; init; }

    /// <summary>UTC instant when the member joined the household.</summary>
    public DateTimeOffset JoinedAt { get; init; } = DateTimeOffset.UtcNow;
}
