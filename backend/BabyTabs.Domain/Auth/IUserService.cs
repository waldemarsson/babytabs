namespace BabyTabs.Domain.Auth;

using BabyTabs.Domain.Common;

/// <summary>Domain contract for mutating user profile fields.</summary>
public interface IUserService
{
    /// <summary>
    /// Updates the display name, language, and timezone for the specified user id (whole-profile
    /// replace, not a partial patch). Returns <see cref="NotFoundException"/> when the user does
    /// not exist.
    /// </summary>
    public Task<Result<User>> UpdateProfileAsync(
        Guid userId,
        string name,
        string language,
        string timezone,
        CancellationToken ct = default);

    /// <summary>Looks up a user by id, or <see langword="null"/> if no such user exists.</summary>
    public Task<User?> GetByIdAsync(Guid userId, CancellationToken ct = default);
}
