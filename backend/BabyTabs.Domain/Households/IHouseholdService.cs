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

    /// <summary>
    /// Replaces the caller household's tracking preferences wholesale. Returns
    /// <see cref="NotFoundException"/> when the caller has no household, or
    /// <see cref="ValidationException"/> when the warning hour is out of range. Deliberately open
    /// to every member, not just admins: unlike invite rotation or member removal this configures
    /// how the shared home screen reads, and a two-caregiver household is poorly served by one of
    /// them having to ask.
    /// </summary>
    public Task<Result<HouseholdSnapshot>> UpdatePreferencesAsync(
        Guid userId,
        HouseholdPreferences preferences,
        CancellationToken ct = default);

    /// <summary>Adds a baby to the caller household.</summary>
    /// <remarks><paramref name="dueDate"/> is optional; see <see cref="Baby.DueDate"/> for why it
    /// exists and what null means. Range checks live at the API boundary, not here.</remarks>
    public Task<Result<BabyRecord>> AddBabyAsync(
        Guid userId,
        string name,
        DateOnly birthDate,
        DateOnly? dueDate,
        AvatarColor avatarColor,
        CancellationToken ct = default);

    /// <summary>Returns a baby when the caller belongs to the owning household.</summary>
    public Task<Result<BabyRecord>> GetBabyAsync(Guid userId, Guid babyId, CancellationToken ct = default);

    /// <summary>
    /// Returns a lightweight household summary (member/baby counts) for the caller, or
    /// <see langword="null"/> when the caller has no household. Used by <c>GET /auth/me</c> so
    /// routing guards need only one request.
    /// </summary>
    public Task<HouseholdSummary?> GetHouseholdSummaryAsync(Guid userId, CancellationToken ct = default);

    /// <summary>
    /// Removes the caller's own membership from their household. Returns
    /// <see cref="NotFoundException"/> when the caller has no household, or
    /// <see cref="ConflictException"/> when the caller is the sole remaining member (they
    /// must delete the household instead). When the caller was admin and other members remain,
    /// the remaining member with the earliest <c>JoinedAt</c> is atomically promoted to admin.
    /// </summary>
    public Task<Result<bool>> LeaveHouseholdAsync(Guid userId, CancellationToken ct = default);

    /// <summary>
    /// Removes another member from the caller's household. Returns
    /// <see cref="ForbiddenException"/> when the caller is not admin,
    /// <see cref="NotFoundException"/> when <paramref name="targetUserId"/> is not a
    /// member of the caller's household, or <see cref="ConflictException"/> when the
    /// target is the caller themselves (use <see cref="LeaveHouseholdAsync"/> instead).
    /// </summary>
    public Task<Result<bool>> RemoveMemberAsync(Guid adminUserId, Guid targetUserId, CancellationToken ct = default);

    /// <summary>
    /// Deletes the caller's household along with its babies and membership row. Returns
    /// <see cref="ForbiddenException"/> when the caller is not admin, or
    /// <see cref="ConflictException"/> when the caller is not the sole remaining member.
    /// </summary>
    public Task<Result<bool>> DeleteHouseholdAsync(Guid userId, CancellationToken ct = default);

    /// <summary>Updates a baby's profile fields. Same membership check as <see cref="GetBabyAsync"/>.</summary>
    /// <remarks>A whole-profile replace, like <c>PATCH /auth/me</c>: passing a null
    /// <paramref name="dueDate"/> clears a previously set one rather than leaving it alone.</remarks>
    public Task<Result<BabyRecord>> UpdateBabyAsync(
        Guid userId,
        Guid babyId,
        string name,
        DateOnly birthDate,
        DateOnly? dueDate,
        AvatarColor avatarColor,
        CancellationToken ct = default);

    /// <summary>Removes a baby. Same membership check as <see cref="GetBabyAsync"/>.</summary>
    public Task<Result<bool>> RemoveBabyAsync(Guid userId, Guid babyId, CancellationToken ct = default);
}
