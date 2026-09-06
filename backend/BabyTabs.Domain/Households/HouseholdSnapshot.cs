namespace BabyTabs.Domain.Households;

/// <summary>Read-model projection of a household membership row.</summary>
/// <param name="UserId">User id for the member.</param>
/// <param name="Name">Display name, if known.</param>
/// <param name="IsAdmin">Whether this member is an admin.</param>
/// <param name="JoinedAt">UTC instant the member joined the household.</param>
public sealed record MemberRecord(Guid UserId, string? Name, bool IsAdmin, DateTimeOffset JoinedAt);

/// <summary>Read-model projection of a baby profile row.</summary>
/// <param name="Id">Baby id.</param>
/// <param name="Name">Baby display name.</param>
/// <param name="BirthDate">Baby birth date.</param>
/// <param name="DueDate">Expected due date, or null when not supplied. See <see cref="Baby.DueDate"/>.</param>
/// <param name="AvatarColor">Baby avatar swatch.</param>
public sealed record BabyRecord(
    Guid Id,
    string Name,
    DateOnly BirthDate,
    DateOnly? DueDate,
    AvatarColor AvatarColor);

/// <summary>Read-model projection for the household screen payload.</summary>
/// <param name="Id">Household id.</param>
/// <param name="InviteCode">Current invite code.</param>
/// <param name="Members">All household members.</param>
/// <param name="Babies">All babies in the household.</param>
/// <param name="Preferences">What the household tracks, and its vitamin D warning settings.</param>
public sealed record HouseholdSnapshot(
    Guid Id,
    string InviteCode,
    IReadOnlyList<MemberRecord> Members,
    IReadOnlyList<BabyRecord> Babies,
    HouseholdPreferences Preferences);

/// <summary>Lightweight household summary for routing/counts (no member/baby detail).</summary>
/// <param name="Id">Household id.</param>
/// <param name="MemberCount">Number of members in the household.</param>
/// <param name="BabyCount">Number of babies in the household.</param>
public sealed record HouseholdSummary(Guid Id, int MemberCount, int BabyCount);
