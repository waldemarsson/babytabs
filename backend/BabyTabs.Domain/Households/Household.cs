namespace BabyTabs.Domain.Households;

/// <summary>A household groups caregivers and babies into one shared timeline space.</summary>
public sealed record Household
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>
    /// Join code displayed to caregivers. Mutable because invite rotation replaces this value.
    /// </summary>
    public required string InviteCode { get; set; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;
}
