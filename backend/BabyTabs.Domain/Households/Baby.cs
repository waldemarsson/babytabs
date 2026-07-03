namespace BabyTabs.Domain.Households;

/// <summary>A baby profile belonging to one household.</summary>
public sealed record Baby
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>Owning household id.</summary>
    public required Guid HouseholdId { get; init; }

    /// <summary>Owning household navigation.</summary>
    public Household? Household { get; init; }

    /// <summary>Display name.</summary>
    public required string Name { get; init; }

    /// <summary>Date of birth.</summary>
    public required DateOnly BirthDate { get; init; }

    /// <summary>Chosen avatar swatch.</summary>
    public required AvatarColor AvatarColor { get; init; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;
}
