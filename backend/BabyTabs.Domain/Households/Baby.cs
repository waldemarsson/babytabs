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

    /// <summary>
    /// Expected due date ("beräknat födelsedatum"), when the caregiver supplied one. Optional, and
    /// null for every baby created before development leaps existed.
    /// </summary>
    /// <remarks>
    /// Recorded solely because the development-leap timeline is measured from the due date, not the
    /// birth date: a baby born five weeks early reaches each leap roughly five weeks after the
    /// birth-date reckoning would predict. Clients fall back to <see cref="BirthDate"/> when this
    /// is null, which is right for a baby born near term and knowingly wrong for a preterm one —
    /// hence offering the field at all. Nothing else in the app reads it.
    /// </remarks>
    public DateOnly? DueDate { get; init; }

    /// <summary>Chosen avatar swatch.</summary>
    public required AvatarColor AvatarColor { get; init; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;
}
