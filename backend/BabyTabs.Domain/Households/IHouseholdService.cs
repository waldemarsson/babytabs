namespace BabyTabs.Domain.Households;

using BabyTabs.Domain.Common;

/// <summary>Service contract for household membership, invite lifecycle, and baby profiles.</summary>
public interface IHouseholdService
{
    /// <summary>Creates a household with the caller as its sole admin member.</summary>
    public Task<Result<HouseholdSnapshot>> CreateHouseholdAsync(Guid userId, CancellationToken ct = default);

    /// <summary>Returns the caller's current household snapshot.</summary>
    public Task<Result<HouseholdSnapshot>> GetCurrentHouseholdAsync(Guid userId, CancellationToken ct = default);

    /// <summary>Joins a household by invite code as a non-admin member.</summary>
    public Task<Result<HouseholdSnapshot>> JoinHouseholdAsync(Guid userId, string inviteCode, CancellationToken ct = default);

    /// <summary>Rotates and returns the caller household's invite code.</summary>
    public Task<Result<string>> RotateInviteCodeAsync(Guid userId, CancellationToken ct = default);

    /// <summary>Adds a baby to the caller household.</summary>
    public Task<Result<BabyRecord>> AddBabyAsync(
        Guid userId,
        string name,
        DateOnly birthDate,
        AvatarColor avatarColor,
        CancellationToken ct = default);

    /// <summary>Returns a baby when the caller belongs to the owning household.</summary>
    public Task<Result<BabyRecord>> GetBabyAsync(Guid userId, Guid babyId, CancellationToken ct = default);
}
